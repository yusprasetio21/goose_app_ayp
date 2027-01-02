/// Baca gambar dari clipboard (Ctrl+V) — Windows via win32 (CF_DIB → BMP → PNG).
///
/// Return bytes PNG siap dipakai sebagai attachment, atau null kalau:
/// bukan Windows, clipboard kosong/bukan gambar, atau konversi gagal.
library;

import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/services.dart' show Clipboard;
import 'package:image/image.dart' as img;
import 'package:win32/win32.dart' as w32;

final Pointer _nullPtr = Pointer.fromAddress(0);

/// Gambar PNG dari clipboard, atau null.
Uint8List? readClipboardImagePng() {
  if (!Platform.isWindows) return null;
  if (w32.OpenClipboard(null).value != true) return null;
  Uint8List? dib;
  try {
    // CF_DIB (8) dulu; Snipping Tool Win11 sering menaruh CF_DIBV5 (17) saja.
    var handle = w32.GetClipboardData(w32.CF_DIB).value;
    if (handle == _nullPtr) {
      handle = w32.GetClipboardData(w32.CF_DIBV5).value;
    }
    if (handle == _nullPtr) return null;
    final hglobal = w32.HGLOBAL(handle as Pointer);
    final locked = w32.GlobalLock(hglobal).value;
    if (locked == _nullPtr) return null;
    try {
      final size = w32.GlobalSize(hglobal).value;
      if (size <= 40) return null; // minimal BITMAPINFOHEADER
      dib = Uint8List.fromList(locked.cast<Uint8>().asTypedList(size));
    } finally {
      w32.GlobalUnlock(hglobal);
    }
  } finally {
    w32.CloseClipboard();
  }
  if (dib == null) return null;
  final decoded = img.decodeBmp(_dibToBmp(dib));
  if (decoded == null) return null;
  return Uint8List.fromList(img.encodePng(decoded));
}

/// Baca teks dari clipboard (fallback Ctrl+V).
Future<String?> readClipboardText() async {
  try {
    return (await Clipboard.getData('text/plain'))?.text;
  } catch (_) {
    return null;
  }
}

/// Bungkus DIB dari clipboard jadi file BMP lengkap (butuh
/// BITMAPFILEHEADER 14 byte di depan).
Uint8List _dibToBmp(Uint8List dib) {
  final bd = ByteData.sublistView(dib);
  final biSize = bd.getUint32(0, Endian.little);
  final bitCount = bd.getUint16(14, Endian.little);
  final clrUsed = bd.getUint32(32, Endian.little);
  final palEntries = bitCount <= 8
      ? (clrUsed != 0 ? clrUsed : (1 << bitCount))
      : 0;
  final offBits = 14 + biSize + palEntries * 4;

  final out = BytesBuilder();
  out.add([0x42, 0x4D]); // 'BM'
  final fileSize = ByteData(4)..setUint32(0, 14 + dib.length, Endian.little);
  out.add(fileSize.buffer.asUint8List());
  out.add(Uint8List(8)); // reserved + reserved
  final offset = ByteData(4)..setUint32(0, offBits, Endian.little);
  out.add(offset.buffer.asUint8List());
  out.add(dib);
  return out.toBytes();
}
