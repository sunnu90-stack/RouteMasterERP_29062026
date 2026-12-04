# Why this folder exists

This is a copy of the `smart_auth` 4.0.1 plugin (MIT licence, see LICENSE),
with one change in `android/.../SmartAuthPlugin.kt`:

- If the OTP SMS arrives while the app is in the background (for example the
  user is looking in their SMS app), Android may block the "Allow NavGati to
  read this message?" pop-up. The plugin now **holds** that pop-up, posts a
  notification "NavGati: your OTP has arrived", and shows the pop-up as soon
  as the app is opened again (within 5 minutes).

The notification text is set from Dart through the `routemaster/otp_notice`
method channel (see `lib/src/otp_sms.dart`).

Same change as in the MITRA app (v1.0.6+7).
