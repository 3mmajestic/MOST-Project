// An optional hint for the device list. Never use UDP metadata to authorise
// a connection, construct a file path or fetch an image.
class PhoneProfile {
  const PhoneProfile(this.model);
  final String model;

  static String clean(Object? input) {
    if (input is! String || input.length > 96 ||
        RegExp(r'[\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]').hasMatch(input)) {
      return '';
    }
    final text = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty || text.length > 64 ||
        const {'unknown', 'null', 'undefined'}.contains(text.toLowerCase())) {
      return '';
    }
    return text;
  }

  static String hardware(Object? maker, Object? product) {
    final brand = clean(maker);
    final model = clean(product);
    if (model.isEmpty || brand.isEmpty ||
        model.toLowerCase().startsWith(brand.toLowerCase())) {
      return model;
    }
    final full = '$brand $model';
    return full.length <= 64 ? full : model;
  }

  static PhoneProfile? parse(Map packet) {
    if (packet['device'] != 'android') return null;
    return PhoneProfile(clean(packet['model']));
  }

  Map<String, String> packet() {
    final label = clean(model);
    return {'device': 'android', if (label.isNotEmpty) 'model': label};
  }
}
