import 'dart:typed_data';

import '../errors.dart';

/// Minimal big-endian writer over a growable byte buffer.
///
/// Deliberately allocation-light: input frames are tiny and emitted at up to
/// 120Hz, so this avoids the churn of `BytesBuilder` plus per-field
/// `ByteData` views.
class ByteWriter {
  ByteWriter([int capacity = 24])
    : _bytes = Uint8List(capacity),
      _view = ByteData(0) {
    _view = ByteData.sublistView(_bytes);
  }

  Uint8List _bytes;
  ByteData _view;
  int _length = 0;

  int get length => _length;

  void _ensure(int extra) {
    final needed = _length + extra;
    if (needed <= _bytes.length) return;
    var capacity = _bytes.isEmpty ? 16 : _bytes.length;
    while (capacity < needed) {
      capacity *= 2;
    }
    final grown = Uint8List(capacity)..setRange(0, _length, _bytes);
    _bytes = grown;
    _view = ByteData.sublistView(grown);
  }

  void writeUint8(int value) {
    _ensure(1);
    _view.setUint8(_length, value & 0xFF);
    _length += 1;
  }

  void writeInt16(int value) {
    _ensure(2);
    _view.setInt16(_length, value);
    _length += 2;
  }

  void writeUint16(int value) {
    _ensure(2);
    _view.setUint16(_length, value & 0xFFFF);
    _length += 2;
  }

  void writeUint32(int value) {
    _ensure(4);
    _view.setUint32(_length, value & 0xFFFFFFFF);
    _length += 4;
  }

  void writeUint64(int value) {
    _ensure(8);
    _view.setUint64(_length, value);
    _length += 8;
  }

  void writeBytes(List<int> value) {
    _ensure(value.length);
    _bytes.setRange(_length, _length + value.length, value);
    _length += value.length;
  }

  /// Returns a copy sized exactly to the written content.
  Uint8List takeBytes() => Uint8List.sublistView(_bytes, 0, _length);
}

/// Minimal big-endian reader with bounds checking.
///
/// Every read is bounds-checked and throws [SlateDecodeException] rather than a
/// `RangeError`, so a malformed or truncated packet from a hostile or buggy
/// peer surfaces as a protocol error the session layer already knows how to
/// handle, instead of an unhandled crash.
class ByteReader {
  ByteReader(Uint8List bytes)
    : _bytes = bytes,
      _view = ByteData.sublistView(bytes);

  final Uint8List _bytes;
  final ByteData _view;
  int _offset = 0;

  int get offset => _offset;
  int get remaining => _bytes.length - _offset;
  bool get isAtEnd => remaining <= 0;

  void _require(int count) {
    if (remaining < count) {
      throw SlateDecodeException(
        'Truncated frame: needed $count byte(s) at offset $_offset '
        'but only $remaining remain.',
      );
    }
  }

  int readUint8() {
    _require(1);
    final value = _view.getUint8(_offset);
    _offset += 1;
    return value;
  }

  int readInt16() {
    _require(2);
    final value = _view.getInt16(_offset);
    _offset += 2;
    return value;
  }

  int readUint16() {
    _require(2);
    final value = _view.getUint16(_offset);
    _offset += 2;
    return value;
  }

  int readUint32() {
    _require(4);
    final value = _view.getUint32(_offset);
    _offset += 4;
    return value;
  }

  int readUint64() {
    _require(8);
    final value = _view.getUint64(_offset);
    _offset += 8;
    return value;
  }

  Uint8List readBytes(int count) {
    _require(count);
    final value = Uint8List.sublistView(_bytes, _offset, _offset + count);
    _offset += count;
    return value;
  }
}
