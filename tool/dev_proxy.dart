// Local web testing proxy for the RVG app.
//
// A Flutter web build running on http://localhost:8080 cannot call
// https://erp.rvgef.org directly: the browser blocks it (CORS) and will not
// keep the Odoo login cookie. This tool serves the built web app AND forwards
// the Odoo requests to the real server from the same address, so the browser
// sees one origin — exactly how the live site behaves.
//
//   flutter build web --release --pwa-strategy=none
//   dart run tool/dev_proxy.dart
//   -> open http://localhost:8080
//
// Options:
//   --port 8080                      local port
//   --target https://erp.rvgef.org   Odoo server to forward to
//   --dir build/web                  folder with the built web app
//   --lan                            also listen on your network (phones)
//
// It talks to the REAL server with real logins, so use it for testing only.
import 'dart:async';
import 'dart:io';

/// Paths that belong to Odoo and are forwarded; everything else is the app.
const List<String> _odooPrefixes = [
  '/web',
  '/jsonrpc',
  '/xmlrpc',
  '/longpolling',
  '/report',
  '/mail',
  '/website',
  '/base',
  '/lunch',
  '/student',
];

const Map<String, String> _mime = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.wasm': 'application/wasm',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain; charset=utf-8',
  '.map': 'application/json; charset=utf-8',
};

const Set<String> _dropRequestHeaders = {
  'host',
  'origin',
  'referer',
  'connection',
  'accept-encoding',
  'content-length',
  'transfer-encoding',
  'upgrade',
};

const Set<String> _dropResponseHeaders = {
  'connection',
  'transfer-encoding',
  'content-length',
  'set-cookie',
  'content-security-policy',
  'strict-transport-security',
};

bool _isOdoo(String path) =>
    _odooPrefixes.any((p) => path == p || path.startsWith('$p/') || path.startsWith('$p?'));

/// Makes a cookie usable on plain http://localhost: drops Secure / Domain /
/// SameSite (SameSite=None would be rejected without Secure).
String _localCookie(String cookie) {
  return cookie
      .split(';')
      .map((part) => part.trim())
      .where((part) {
        final p = part.toLowerCase();
        return p != 'secure' && !p.startsWith('domain=') && !p.startsWith('samesite=');
      })
      .join('; ');
}

Future<void> main(List<String> args) async {
  var port = 8080;
  var target = 'https://erp.rvgef.org';
  var dir = 'build/web';
  var lan = false;

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--port':
        port = int.parse(args[++i]);
        break;
      case '--target':
        target = args[++i];
        break;
      case '--dir':
        dir = args[++i];
        break;
      case '--lan':
        lan = true;
        break;
      default:
        stderr.writeln('Unknown option: ${args[i]}');
        exit(64);
    }
  }

  final root = Directory(dir);
  if (!root.existsSync()) {
    stderr.writeln('Folder "$dir" not found. Build the web app first:\n'
        '  flutter build web --release --pwa-strategy=none');
    exit(1);
  }

  final upstream = Uri.parse(target);
  final client = HttpClient()..autoUncompress = false;

  HttpServer server;
  try {
    server = await HttpServer.bind(
        lan ? InternetAddress.anyIPv4 : InternetAddress.loopbackIPv4, port);
  } on SocketException catch (e) {
    stderr.writeln('Cannot listen on port $port (${e.osError?.message ?? e.message}). '
        'Something else may be using it — try --port 8081.');
    exit(1);
  }

  stdout.writeln('RVG dev proxy running.');
  stdout.writeln('  App:      http://localhost:$port   (serving ${root.absolute.path})');
  stdout.writeln('  Odoo:     $target   (forwarded: ${_odooPrefixes.join(' ')})');
  stdout.writeln('Press Ctrl+C to stop.');

  await for (final req in server) {
    unawaited(_handle(req, root, upstream, client));
  }
}

Future<void> _handle(HttpRequest req, Directory root, Uri upstream, HttpClient client) async {
  try {
    if (_isOdoo(req.uri.path)) {
      await _proxy(req, upstream, client);
    } else {
      await _serveStatic(req, root);
    }
  } catch (e) {
    try {
      req.response
        ..statusCode = HttpStatus.badGateway
        ..headers.contentType = ContentType.text
        ..write('Dev proxy error: $e');
      await req.response.close();
    } catch (_) {}
  }
}

Future<void> _proxy(HttpRequest req, Uri upstream, HttpClient client) async {
  final url = upstream.replace(
    path: req.uri.path,
    query: req.uri.hasQuery ? req.uri.query : null,
  );

  final up = await client.openUrl(req.method, url);
  up.followRedirects = false;
  req.headers.forEach((name, values) {
    if (_dropRequestHeaders.contains(name.toLowerCase())) return;
    for (final v in values) {
      up.headers.add(name, v);
    }
  });
  if (req.contentLength >= 0) up.contentLength = req.contentLength;
  await up.addStream(req);
  final res = await up.close();

  final out = req.response..statusCode = res.statusCode;
  final localOrigin = 'http://${req.headers.host ?? 'localhost'}:${req.connectionInfo?.localPort ?? 8080}';

  res.headers.forEach((name, values) {
    final n = name.toLowerCase();
    if (_dropResponseHeaders.contains(n)) return;
    for (final v in values) {
      if (n == 'location') {
        out.headers.add(name, v.replaceFirst(upstream.origin, localOrigin));
      } else {
        out.headers.add(name, v);
      }
    }
  });
  for (final cookie in res.headers['set-cookie'] ?? const <String>[]) {
    out.headers.add('set-cookie', _localCookie(cookie));
  }
  if (res.contentLength >= 0) out.contentLength = res.contentLength;

  await out.addStream(res);
  await out.close();
}

Future<void> _serveStatic(HttpRequest req, Directory root) async {
  var rel = Uri.decodeComponent(req.uri.path);
  if (rel.contains('..')) {
    req.response.statusCode = HttpStatus.forbidden;
    await req.response.close();
    return;
  }
  if (rel.endsWith('/')) rel += 'index.html';

  var file = File('${root.path}$rel');
  if (!file.existsSync()) {
    // Single-page app: unknown paths without an extension get index.html.
    final last = rel.split('/').last;
    if (last.contains('.')) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    file = File('${root.path}/index.html');
  }

  final dot = file.path.lastIndexOf('.');
  final ext = dot < 0 ? '' : file.path.substring(dot).toLowerCase();
  req.response
    ..headers.set('content-type', _mime[ext] ?? 'application/octet-stream')
    ..headers.set('cache-control', 'no-store')
    ..contentLength = await file.length();
  await req.response.addStream(file.openRead());
  await req.response.close();
}
