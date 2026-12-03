import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/core/access_keys.dart';

void main() {
  test('accepts generated SHA access keys', () {
    expect(
      AccessKeys.accepts(
        'f719eee125063987c369a863009c32bff104c4885a640a4f0764f611cbd82bd4',
      ),
      isTrue,
    );
  });

  test('normalizes pasted access keys', () {
    expect(
      AccessKeys.accepts(
        'F719 EEE1 2506 3987 C369 A863 009C 32BF F104 C488 5A64 0A4F 0764 F611 CBD8 2BD4',
      ),
      isTrue,
    );
  });

  test('rejects unknown access keys', () {
    expect(AccessKeys.accepts('not-a-real-key'), isFalse);
  });

  test('detects previously used keys after normalization', () {
    final usedKeys = [
      'f719eee125063987c369a863009c32bff104c4885a640a4f0764f611cbd82bd4',
    ];

    expect(
      AccessKeys.hasBeenUsed(
        'F719 EEE1 2506 3987 C369 A863 009C 32BF F104 C488 5A64 0A4F 0764 F611 CBD8 2BD4',
        usedKeys,
      ),
      isTrue,
    );
  });

  test('marks keys as used only once', () {
    final usedKeys = AccessKeys.markUsed(
      'f719eee125063987c369a863009c32bff104c4885a640a4f0764f611cbd82bd4',
      const [],
    );
    final repeatedUsedKeys = AccessKeys.markUsed(
      'F719 EEE1 2506 3987 C369 A863 009C 32BF F104 C488 5A64 0A4F 0764 F611 CBD8 2BD4',
      usedKeys,
    );

    expect(usedKeys, hasLength(1));
    expect(repeatedUsedKeys, hasLength(1));
  });
}
