/// A map of the [capacity] entries read or written last.
final class LruMap<K, V extends Object> {
  /// An empty map of at most [capacity] entries.
  LruMap(this.capacity);

  /// The most entries the map holds.
  final int capacity;

  // In order of use, the entry used longest ago first.
  final Map<K, V> _entries = {};

  /// The value of [key], which becomes the entry used last.
  V? operator [](K key) {
    final value = _entries.remove(key);
    if (value != null) _entries[key] = value;
    return value;
  }

  /// Sets the value of [key], dropping the entry used longest ago when the
  /// map is full.
  void operator []=(K key, V value) {
    _entries.remove(key);
    _entries[key] = value;
    if (_entries.length > capacity) _entries.remove(_entries.keys.first);
  }

  /// Drops every entry.
  void clear() => _entries.clear();
}
