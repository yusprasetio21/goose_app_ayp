/// Baca gambar dari clipboard (Ctrl+V) — Windows via win32.
///
/// Urutan baca: format 'PNG' terdaftar (raw PNG; Chrome/Edge/modern app) →
/// CF_DIB (8) → CF_DIBV5 (17; Snipping Tool Win11).
///
/// Return bytes PNG siap dipakai sebagai attachment, atau null kalau:
/// bukan Windows, clipboard kosong/bukan gambar, atau konversi gagal.
library;

import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:image/image.dart' as img;
import 'package:win32/win32.dart' as w32;

final Pointer _nullPtr = Pointer.fromAddress(0);

/// Gambar PNG dari clipboard, atau null.
Uint8List? readClipboardImagePng() {
  if (!Platform.isWindows) return null;
  if (w32.OpenClipboard(null).value != true) return null;
  Uint8List? result;
  try {
    // 1) Format 'PNG' terdaftar: berisi file PNG utuh, tanpa konversi.
    final arena = Arena();
    final pngName = 'PNG'.toPcwstr(allocator: arena);
    final pngFmt = w32.RegisterClipboardFormat(pngName).value;
    arena.releaseAll();
    if (pngFmt != 0) {
      final raw = _readGlobal(w32.CLIPBOARD_FORMAT(pngFmt));
      if (raw != null &&
          raw.length > 8 &&
          raw[0] == 0x89 &&
          raw[1] == 0x50 &&
          raw[2] == 0x4E &&
          raw[3] == 0x47) {
        result = raw;
      }
    }
    // 2) CF_DIB (8) dulu; Snipping Tool Win11 sering menaruh CF_DIBV5 (17)
    //    saja.
    if (result == null) {
      var dib = _readGlobal(w32.CF_DIB);
      if (dib == null || dib.length <= 40) {
        dib = _readGlobal(w32.CF_DIBV5);
      }
      if (dib != null && dib.length > 40) {
        try {
          final decoded = img.decodeBmp(_dibToBmp(dib));
          if (decoded != null) {
            result = Uint8List.fromList(img.encodePng(decoded));
          }
        } catch (_) {
          result =
              null; // decoder gagal → anggap tidak ada gambar, jangan throw
        }
      }
    }
  } finally {
    w32.CloseClipboard();
  }
  return result;
}

/// Baca seluruh isi satu format clipboard (blok memori global).
Uint8List? _readGlobal(w32.CLIPBOARD_FORMAT format) {
  final handle = w32.GetClipboardData(format).value;
  if (handle == _nullPtr) return null;
  final hglobal = w32.HGLOBAL(handle as Pointer);
  final locked = w32.GlobalLock(hglobal).value;
  if (locked == _nullPtr) return null;
  try {
    final size = w32.GlobalSize(hglobal).value;
    if (size == 0) return null;
    return Uint8List.fromList(locked.cast<Uint8>().asTypedList(size));
  } finally {
    w32.GlobalUnlock(hglobal);
  }
}

/// Baca teks dari clipboard (fallback Ctrl+V).
Future<String?> readClipboardText() async {
  try {
    return (await Clipboard.getData('text/plain'))?.text;
  } catch (_) {
    return null;
  }
}

/// Bungkus DIB dari clipboard jadi file BMP lengkap.
///
/// BITMAPFILEHEADER 14 byte: 'BM'(2) + bfSize(4) + reserved(2+2) + offBits(4).
Uint8List _dibToBmp(Uint8List dib) {
  final bd = ByteData.sublistView(dib);
  final biSize = bd.getUint32(0, Endian.little);
  final bitCount = bd.getUint16(14, Endian.little);
  final compression = bd.getUint32(16, Endian.little);
  final clrUsed = bd.getUint32(32, Endian.little);
  final palEntries = bitCount <= 8
      ? (clrUsed != 0 ? clrUsed : (1 << bitCount))
      : 0;
  // BI_BITFIELDS (3) / BI_ALPHABITFIELDS (6) dengan BITMAPINFOHEADER (40):
  // color mask disimpan SETELAH header (12/16 byte). Untuk header >= 52
  // (BITMAPV4HEADER/V5) mask sudah termasuk di dalam header.
  final maskExtra = biSize == 40
      ? (compression == 3 ? 12 : (compression == 6 ? 16 : 0))
      : 0;
  final offBits = 14 + biSize + maskExtra + palEntries * 4;

  final out = BytesBuilder();
  out.add([0x42, 0x4D]); // 'BM'
  final fileSize = ByteData(4)
    ..setUint32(0, offBits + dib.length, Endian.little);
  out.add(fileSize.buffer.asUint8List());
  out.add(Uint8List(4)); // bfReserved1 + bfReserved2 = 4 byte
  final offset = ByteData(4)..setUint32(0, offBits, Endian.little);
  out.add(offset.buffer.asUint8List());
  out.add(dib);
  return out.toBytes();
}
