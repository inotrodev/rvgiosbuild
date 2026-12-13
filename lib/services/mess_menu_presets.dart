/// Weekly mess menus transcribed from the RVG Mess Committee's PDF menus.
///
/// Each month's menu is one Monday-to-Sunday table that repeats all month,
/// so a preset is just seven days of meals; [MessMenuPreset.expand] turns it
/// into one record per date for the Odoo `rvg.mess.menu` model.

class MealEntry {
  final List<String> dishes;
  final String special;

  const MealEntry(this.dishes, {this.special = ''});
}

class MessMenuPreset {
  final String name;

  /// Keyed by weekday (DateTime.monday = 1 ... DateTime.sunday = 7), then by
  /// meal key ('breakfast' / 'lunch' / 'dinner').
  final Map<int, Map<String, MealEntry>> week;

  const MessMenuPreset(this.name, this.week);

  /// One record per date in [from]..[to] (inclusive) and meal, in the shape
  /// `rvg.mess.menu.upsert_menus` expects.
  List<Map<String, dynamic>> expand(DateTime from, DateTime to) {
    String two(int n) => n.toString().padLeft(2, '0');
    final out = <Map<String, dynamic>>[];
    var d = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day);
    while (!d.isAfter(end)) {
      final day = week[d.weekday];
      if (day != null) {
        day.forEach((meal, entry) {
          out.add({
            'date': '${d.year}-${two(d.month)}-${two(d.day)}',
            'meal': meal,
            'items': entry.dishes.join('\n'),
            'special': entry.special,
          });
        });
      }
      d = d.add(const Duration(days: 1));
    }
    return out;
  }
}

class MessMenuPresets {
  MessMenuPresets._();

  static const List<MessMenuPreset> all = [november1to15, november2026];

  /// "Mess Menu - 01 Nov to 15 Nov 2026" (RVG Mess Committee).
  static const MessMenuPreset november1to15 = MessMenuPreset('01 - 15 Nov 2026', {
    DateTime.monday: {
      'breakfast': MealEntry(['Sabudana Khichdi', 'Batata Poha', 'Vegetable Sandwich']),
      'lunch': MealEntry([
        'Dal Tadka',
        'Chana Masala',
        'Aloo Phool Gobhi',
        'Rice',
        'Fulka / Methi Paratha',
      ]),
      'dinner': MealEntry([
        'Moong Dal',
        'Masala Bhindi',
        'Veg Kolhapuri',
        'Fulka',
        'Matar Pulao',
      ]),
    },
    DateTime.tuesday: {
      'breakfast': MealEntry(['Pyaaz Kachori', 'Upma with Coconut Chutney', 'Methi Thepla']),
      'lunch': MealEntry([
        'Dal Palak',
        'Soybean Wadi with Gravy',
        'Dahi Bhindi',
        'Tomato Rasam Rice',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Dal Fry',
        'Aloo Matar Tamatar Rassa',
        'Baby Corn Shimla Gravy',
        'Fulka / Masala Puri',
        'Tawa Pulao',
      ]),
    },
    DateTime.wednesday: {
      'breakfast': MealEntry(['Indori Poha with Jeeravan', 'Khaman Dhokla', 'Sabudana Khichdi']),
      'lunch': MealEntry([
        'Mix Dal',
        'Punjabi Rajma',
        'Masala Gawar',
        'Plain Rice',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Laccha Pyaaz',
        'Punjabi Chole Bhature',
        'Dal Tadka',
        'Fulka',
        'Achari Aloo',
      ]),
    },
    DateTime.thursday: {
      'breakfast': MealEntry(['Samosa with Chutney', 'Pav', 'Daal Pakvan']),
      'lunch': MealEntry([
        'Chana Dal Marwadi',
        'Moong with Gravy',
        'Turai Masala',
        'Masala Pulao',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Tuvar Dal',
        'Dry Aloo Pyaaz Masala',
        'Patta Gobhi Matar',
        'Jeera Rice',
        'Fulka',
      ]),
    },
    DateTime.friday: {
      'breakfast': MealEntry(['Dahi Papdi Chaat', 'Uthappam', 'Vegetable Pongal']),
      'lunch': MealEntry([
        'Mangodi Kadhi Dal',
        'Rajma',
        'Gobi Matar',
        'Jeera Rice',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Marwadi Dal Tadka',
        'Lauki Kofta',
        'Palak Paneer',
        'Fulka / Bhakri',
        'Veg Pulao',
      ]),
    },
    DateTime.saturday: {
      'breakfast': MealEntry(['Medu Vada Sambhar', 'Daabeli', 'Daal Kachodi']),
      'lunch': MealEntry([
        'Masoor Dal Fry',
        'Chowla Masala',
        'Dry Aloo Pyaaz Masala',
        'Lemon Rice with Raita',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Pav Bhaji',
        'Veg Biryani',
        'Raita',
        'Black Dal Tadka',
        'Fulka',
      ]),
    },
    DateTime.sunday: {
      'breakfast': MealEntry(['Dosa Sambhar', 'Misal Pav', 'Rava Shera']),
      'lunch': MealEntry(
        [
          'Palak Paneer or Punjabi Chole',
          'Dum Aloo Kashmiri',
          'Puri or Fulka',
          'Jeera Rice',
          'Jalebi',
        ],
        special: 'Alternative: Dal Bati Churma, Dry Besan Gatta, '
            'Spicy Garlic Chutney, Plain Rice, Rabadi',
      ),
      'dinner': MealEntry(['Evening off - no dinner']),
    },
  });

  /// "Mess Menu - November 2026" (RVG Mess Committee) — the earlier
  /// full-month table.
  static const MessMenuPreset november2026 =
      MessMenuPreset('November 2026 (full-month table)', {
    DateTime.monday: {
      'breakfast': MealEntry(['Sabudana Khichdi', 'Batata Poha', 'Vegetable Sandwich']),
      'lunch': MealEntry([
        'Cucumber Onion Salad',
        'Dal Tadka',
        'Chana Masala',
        'Aloo Phool Gobhi',
        'Fulka',
        'Rice',
      ]),
      'dinner': MealEntry([
        'Kakdi Tamatar Pyaaz Salad',
        'Moong Dal',
        'Veg Kohlapuri',
        'Masala Bhindi',
        'Fulka',
        'Matar Pulao',
      ]),
    },
    DateTime.tuesday: {
      'breakfast': MealEntry(['Pyaaz Kachori', 'Upma', 'Methi Thepla']),
      'lunch': MealEntry([
        'Sliced Tomato',
        'Dal Palak',
        'Chole',
        'Besan Mirchi',
        'Tomato Rasam Rice',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Onion Salad',
        'Dal Fry',
        'Aloo Matar Tamatar',
        'Corn Shimla Gravy',
        'Fulka',
        'Tawa Pulav',
      ]),
    },
    DateTime.wednesday: {
      'breakfast': MealEntry(['Indori Poha with Jeerawan', 'Khaman Dhokla']),
      'lunch': MealEntry([
        'Pyaaz Tamatar Salad',
        'Mix Dal',
        'Punjabi Rajma',
        'Masala Gawar',
        'Plain Rice',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Laccha Pyaaz',
        'Punjabi Chole Bhature',
        'Dal Tadka',
        'Fulka',
        'Jeera Rice',
      ]),
    },
    DateTime.thursday: {
      'breakfast': MealEntry(['Samosa', 'Pav', 'Daal Pakwaan']),
      'lunch': MealEntry([
        'Onion Tamatar',
        'Kadhi',
        'Moong with Gravy',
        'Bhindi Pyaaz',
        'Masala Pulao',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Onion Salad',
        'Tuvar Daal',
        'Dry Aloo Pyaaz Masala',
        'Patta Gobhi Matar',
        'Jeera Rice',
        'Fulka',
      ]),
    },
    DateTime.friday: {
      'breakfast': MealEntry(['Poha', 'Paneer Paratha']),
      'lunch': MealEntry([
        'Sliced Onion',
        'Daal',
        'Mix Veg Cream',
        'Beans Ki Sabzi',
        'Jeera Rice',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Kachumber',
        'Marwadi Dal Tadka',
        'Chana Masala',
        'Palak Paneer',
        'Fulka / Bhakri',
        'Veg Pulav',
      ]),
    },
    DateTime.saturday: {
      'breakfast': MealEntry(['Daabeli', 'Daal Kachori']),
      'lunch': MealEntry([
        'Tomato Salad',
        'Masoor Dal Fry',
        'Chawla Masala',
        'Dry Aloo Pyaaz Masala',
        'Lemon Rice',
        'Fulka',
      ]),
      'dinner': MealEntry([
        'Onion Salad',
        'Pav Bhaji',
        'Veg Biryani',
        'Raita',
        'Daal',
        'Fulka',
      ]),
    },
    DateTime.sunday: {
      'breakfast': MealEntry(['Dosa Sambhar', 'Uttapam']),
      'lunch': MealEntry(
        [
          'Palak Paneer or Punjabi Chole',
          'Jeera Aloo',
          'Puri or Fulka',
          'Jeera Rice',
          'Jalebi',
        ],
        special: 'Alternative: Dal Bati Churma, Dry Besan Gatta, '
            'Spicy Garlic Chutney, Plain Rice',
      ),
      'dinner': MealEntry(['Evening off - no dinner']),
    },
  });
}
