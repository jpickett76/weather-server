/// Where alerts stand on this phone.
enum PushState {
  /// This browser can't receive web push.
  unsupported,

  /// An iPhone or iPad in Safari: alerts only work once the app is added to the Home Screen and opened from there.
  needsHomeScreen,

  /// Not turned on yet.
  off,

  /// The person said no; only the phone's settings can change that.
  denied,

  /// On, and the servers have this phone's notification address.
  on,
}
