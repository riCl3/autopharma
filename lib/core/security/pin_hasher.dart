import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Pure-Dart salted SHA-256 helper for offline employee PIN/password hashing.
/// Format stored in DB: `<16-byte-hex-salt>:<64-hex-sha256-digest>`.
abstract final class PinHasher {
  static final _rng = Random.secure();

  static String hash(String secret) {
    final saltBytes = Uint8List.fromList([
      for (var i = 0; i < 16; i++) _rng.nextInt(256),
    ]);
    final saltHex = _toHex(saltBytes);
    final digest = _sha256Hex(utf8.encode('$saltHex:$secret'));
    return '$saltHex:$digest';
  }

  static bool verify(String secret, String storedHash) {
    final sep = storedHash.indexOf(':');
    if (sep <= 0) return false;
    final saltHex = storedHash.substring(0, sep);
    final expectedHex = storedHash.substring(sep + 1);
    final actualHex = _sha256Hex(utf8.encode('$saltHex:$secret'));
    if (actualHex.length != expectedHex.length) return false;
    var diff = 0;
    for (var i = 0; i < actualHex.length; i++) {
      diff |= actualHex.codeUnitAt(i) ^ expectedHex.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _toHex(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static const _k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static String _sha256Hex(List<int> input) {
    final bitLen = input.length * 8;
    final padded = <int>[...input, 0x80];
    while ((padded.length % 64) != 56) {
      padded.add(0);
    }
    for (var shift = 56; shift >= 0; shift -= 8) {
      padded.add((bitLen >> shift) & 0xff);
    }

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    const m32 = 0xffffffff;
    int rotr(int x, int n) => ((x & m32) >> n) | ((x << (32 - n)) & m32);

    final w = List<int>.filled(64, 0);
    for (var offset = 0; offset < padded.length; offset += 64) {
      for (var i = 0; i < 16; i++) {
        final j = offset + i * 4;
        w[i] =
            ((padded[j] << 24) |
                (padded[j + 1] << 16) |
                (padded[j + 2] << 8) |
                padded[j + 3]) &
            m32;
      }
      for (var i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & m32;
      }

      var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (var i = 0; i < 64; i++) {
        final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        final ch = (e & f) ^ ((~e & m32) & g);
        final temp1 = (h + s1 + ch + _k[i] + w[i]) & m32;
        final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & m32;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & m32;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & m32;
      }

      h0 = (h0 + a) & m32;
      h1 = (h1 + b) & m32;
      h2 = (h2 + c) & m32;
      h3 = (h3 + d) & m32;
      h4 = (h4 + e) & m32;
      h5 = (h5 + f) & m32;
      h6 = (h6 + g) & m32;
      h7 = (h7 + h) & m32;
    }

    final out = <int>[];
    for (final hVal in [h0, h1, h2, h3, h4, h5, h6, h7]) {
      out.add((hVal >> 24) & 0xff);
      out.add((hVal >> 16) & 0xff);
      out.add((hVal >> 8) & 0xff);
      out.add(hVal & 0xff);
    }
    return _toHex(out);
  }
}
