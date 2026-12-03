class AccessKeys {
  static const sharedPreferenceKey = 'access_key_value';
  static const usedSharedPreferenceKey = 'used_access_key_values';

  static const values = {
    'f719eee125063987c369a863009c32bff104c4885a640a4f0764f611cbd82bd4',
    '2250f9d6a532ab98a6369035fbe532a900b451a41c21aa404d8397235a41accd',
    '3cd382c788cbb89e03eab9126ee065d02d328da3d3fcfc260436465aef6be029',
    '66b7cda4b3b73d53d2f9b2d9b3e183f57094b8dc83c5440ef2c983d4383137e9',
    '3cae81cdfe06f873e3be7a54bbdb0b4daa47fb6ffe18afcf22cdbd41ad57e984',
    '3fd8ddaac539fb3297f676e25f89a049cb33349ea428e9e62af91b3af2ebacb4',
    '3d6b285a3fea33cce9e40c93c86d3778a3df52cbd37ff50d54e039aee6568e9a',
    'ba945ff20e5359661b9ee9f73d15737fc90f45770215d10ee86092dfc4da553c',
    '6012615c97131d29cd4bdb502e02e93f4bbcbf8a50a1d89f98d1d0d0bef94357',
    'b8377e38cf166306bf1cf86a5f913e804ada81b4c6a88e0aec32b34796483b46',
  };

  static String normalize(String value) {
    return value.trim().toLowerCase().replaceAll(RegExp(r'[^a-f0-9]'), '');
  }

  static bool accepts(String value) => values.contains(normalize(value));

  static bool hasBeenUsed(String value, List<String> usedKeys) {
    return usedKeys.map(normalize).contains(normalize(value));
  }

  static List<String> markUsed(String value, List<String> usedKeys) {
    final normalizedValue = normalize(value);
    final normalizedUsedKeys = usedKeys.map(normalize).toSet();
    normalizedUsedKeys.add(normalizedValue);
    return normalizedUsedKeys.toList(growable: false);
  }
}
