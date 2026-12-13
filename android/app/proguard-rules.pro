# This project enables minifyEnabled/shrinkResources for release builds
# (android/app/build.gradle), which references this file — Gradle fails the
# release build entirely if it's missing. Flutter's own engine/plugin aars
# ship their own consumer-rules.pro, so most plugins (odoo_rpc, fl_chart,
# shared_preferences, path_provider, image_picker, open_file, url_launcher)
# need nothing extra here. The two things below are NOT covered by any
# library's consumer rules and WILL break in a release-only, hard-to-debug
# way without them.

# --- Razorpay (razorpay_flutter) ---
# Required by Razorpay's own integration docs: R8 strips/renames classes
# their SDK reaches via reflection otherwise, breaking checkout in release
# builds while working fine in debug.
-keepattributes *Annotation*
-dontwarn com.razorpay.**
-keep class com.razorpay.** { *; }
-optimizations !method/inlining/*
-keepclasseswithmembers class * {
    public void onPayment*(...);
}

# --- NoticeCheckWorker (androidx.work.Worker) ---
# WorkManager instantiates this app-specific Worker subclass by class name
# via reflection at runtime; it is app code, not library code, so AndroidX
# work-runtime's own consumer rules don't know to keep it. Without this,
# scheduled/immediate notice checks silently stop working in release builds.
-keep class com.inotro.erp.NoticeCheckWorker { *; }
