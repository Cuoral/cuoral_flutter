# Cuoral for Flutter

Add Cuoral's live chat, ticket support, screen recording and customer analytics to your Flutter app.

- [Quick start](#quick-start)
- [Tell Cuoral who the customer is](#tell-cuoral-who-the-customer-is)
- [Show signed-in customers their tickets](#show-signed-in-customers-their-tickets)
- [Open the chat your own way](#open-the-chat-your-own-way)
- [Track what customers do](#track-what-customers-do)
- [Screen recording](#screen-recording)
- [Reference](#reference)
- [Troubleshooting](#troubleshooting)

## Before you start

- Dart 3.7 or later, on iOS 12+ or Android 5.0+ (API 21)
- Your **public key**. In the Cuoral dashboard, open **Configurations → Widget Integration** and copy it.

## Quick start

**1. Add the package** to `pubspec.yaml`, then run `flutter pub get`:

```yaml
dependencies:
  cuoral_flutter: ^0.1.21
```

**2. Set the minimum platform versions.**

- iOS: in `ios/Podfile`, set `platform :ios, '12.0'`, then run `cd ios && pod install && cd ..`.
- Android: in `android/app/build.gradle`, set `minSdkVersion 21`.

**3. Start Cuoral** in `main()`, before your app runs:

```dart
import 'package:flutter/material.dart';
import 'package:cuoral_flutter/cuoral_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Cuoral.instance.initialize(publicKey: 'your-public-key');

  // Reports crashes in your app to Cuoral
  CuoralErrorHandler.runApp(() => runApp(const MyApp()));
}
```

**4. Track screens** by adding the observer to your app:

```dart
MaterialApp(
  navigatorObservers: [CuoralNavigatorObserver()],
  home: const HomePage(),
);
```

**5. Add the chat button** on top of a screen:

```dart
Stack(
  children: [
    const Scaffold(body: Center(child: Text('Welcome!'))),
    CuoralLauncher(publicKey: 'your-public-key'),
  ],
);
```

**6. Run your app.** A chat button appears in the bottom-right corner. Tap it to open the chat.

## Tell Cuoral who the customer is

If the customer is signed in to your app, pass their details in two places: to `initialize`, for analytics, and to the chat, so it skips asking for them and your agents see who they're talking to.

```dart
await Cuoral.instance.initialize(
  publicKey: 'your-public-key',
  email: user.email,
  firstName: user.firstName,
  lastName: user.lastName,
);

CuoralLauncher(
  publicKey: 'your-public-key',
  email: user.email,
  firstName: user.firstName,
  lastName: user.lastName,
);
```

Pass the email and both names. In the chat, if you also pass a signed-in user token (next section), the email and one name are enough.

## Show signed-in customers their tickets

Anyone can type an email into a chat, so Cuoral only shows a customer their **tickets** and their **past chats from other devices** when your server proves they're signed in. Your server does this by signing a short token.

### What your customers see

| | With a valid token | Without a token (or an expired one) |
| --- | --- | --- |
| Chat | ✅ | ✅ |
| Tickets tab | ✅ See and create their tickets | Hidden |
| Past chats | Chats made while signed in, from any device, plus chats from this device | Only chats from this device |
| Your agents see | **Verified** | **Email not verified** |

### 1. Create your identity secret

In the Cuoral dashboard, open **Developer → Identity verification** and create your secret. Keep it on your server only: never put it in your app.

> **Timing matters.** Until you create the secret, past chats still load by email alone, as they always have. Creating it switches to the rules above straight away, so release your app update first, then create the secret.

### 2. Sign a token on your server

The token holds the customer's email and an expiry time. One hour is a good default. It's a standard JWT signed with HS256, so any JWT library works. In Node.js:

```js
const jwt = require('jsonwebtoken');

const userToken = jwt.sign({ email: user.email }, process.env.CUORAL_IDENTITY_SECRET, {
  algorithm: 'HS256',
  expiresIn: '1h',
});
```

### 3. Pass the token to the app

Send the token to your app and pass it with the **same email**:

```dart
CuoralLauncher(
  publicKey: 'your-public-key',
  email: user.email,
  firstName: user.firstName,
  userToken: userToken,
);
```

`CuoralWidget` and `CuoralLauncher.open` take `userToken` the same way.

### 4. Keep the token fresh

A token stops working when it expires. The chat keeps working, but the Tickets tab disappears until it gets a new one. Apps often stay open for hours, so the simplest way is to get a fresh token each time the customer opens the chat:

```dart
ElevatedButton(
  onPressed: () async {
    // Your own call to your server, which signs the token
    final userToken = await getCuoralTokenFromYourServer();
    if (!context.mounted) return;
    CuoralLauncher.open(
      context,
      publicKey: 'your-public-key',
      email: user.email,
      firstName: user.firstName,
      userToken: userToken,
    );
  },
  child: const Text('Contact support'),
);
```

Using the `CuoralLauncher` button instead? Refresh the token before it expires and rebuild the button with the new one. When `userToken` changes, an open chat reloads with it.

### When the customer signs out

Stop passing `userToken` and their details, and clear their Cuoral session:

```dart
await Cuoral.instance.clearSession();
```

## Open the chat your own way

**From your own button, menu or screen**, with no chat button on screen:

```dart
CuoralLauncher.open(context, publicKey: 'your-public-key');
```

**Inside a screen**, instead of as a pop-up:

```dart
CuoralWidget(publicKey: 'your-public-key', email: user.email, firstName: user.firstName);
```

## Track what customers do

Once Cuoral has started, and if Customer Intelligence is turned on for your organization, these are sent to the customer's timeline in Cuoral without any extra code:

- **Screens**, from `CuoralNavigatorObserver`. Named routes, like `Navigator.pushNamed(context, '/product-details')`, give the clearest names.
- **Failed network requests** (status 400 or above, or no response), from every HTTP package your app uses.
- **Crashes in your Dart code**, when you start your app with `CuoralErrorHandler.runApp`.
- **Native crashes** on iOS and Android.

**Your own events**, with a name, a category and any details:

```dart
await Cuoral.instance.trackCustomEvent(
  name: 'add_to_cart',
  category: 'conversion',
  properties: {'product_id': 'SKU-12345', 'price': 29.99, 'quantity': 2},
);
```

Suggested categories: `user_action`, `conversion`, `engagement` and `preferences`.

**Send something yourself**, when automatic tracking doesn't cover it:

```dart
await Cuoral.instance.trackPageView('/checkout/payment', referrer: '/checkout/shipping');

await Cuoral.instance.trackConsoleError(
  message: 'Payment validation failed',
  stackTrace: stackTrace.toString(),
);

await Cuoral.instance.trackNetworkError(
  url: 'https://api.example.com/payment',
  method: 'POST',
  status: 400,
  duration: 1234,
  error: 'Invalid card number',
);
```

Events are sent in groups of up to 10, every 2 seconds. If more than 30 are waiting, the oldest are dropped. To send them now, for example before the app closes, call `await Cuoral.instance.flush();`. Never put passwords or card numbers in event details.

## Screen recording

The chat has a record button, so customers can show your team what went wrong. They're asked for permission first, and the recording is attached to their conversation. You don't need to write any code for this.

On iOS, recording with sound needs a reason in `Info.plist`:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>Record your screen with sound to help our support team understand the issue</string>
```

To start and stop a recording from your own code:

```dart
if (await CuoralPlatform.instance.isRecordingAvailable()) {
  await CuoralPlatform.instance.startRecording(withAudio: true);
  // ... later
  final String? filePath = await CuoralPlatform.instance.stopRecording();
}
```

## Reference

**`CuoralLauncher`**: a floating chat button that opens the chat.

| Option | Default | What it does |
| --- | --- | --- |
| `publicKey` | **Required** | Your public key. |
| `email`, `firstName`, `lastName` | none | The customer's details. |
| `userToken` | none | A signed-in user token from your server. |
| `backgroundColor` | `Colors.blueAccent` | The button's color. |
| `icon` | `Icon(Icons.chat)` | What the button shows. |
| `isVisible` | `true` | Set to `false` to hide the button. |
| `position` | `Alignment.bottomRight` | Where the button sits. |

`CuoralLauncher.open(context, …)` takes `publicKey`, `email`, `firstName`, `lastName` and `userToken`.

**`CuoralWidget`**: the chat itself, to place in a screen. It takes `publicKey`, `email`, `firstName`, `lastName` and `userToken`, plus `showWidget` (default `true`).

**`Cuoral.instance`**

| Method | What it does |
| --- | --- |
| `initialize(publicKey, email?, firstName?, lastName?)` | Starts Cuoral. Call it once, in `main()`. |
| `trackCustomEvent(name, category, properties?)` | Records one of your own events. |
| `trackPageView(screenName, referrer?)` | Records a screen view. |
| `trackConsoleError(message, stackTrace?)` | Records an error. |
| `trackNetworkError(url, method, status, duration, error?)` | Records a failed request. |
| `flush()` | Sends any events still waiting. |
| `clearSession()` | Ends the customer's Cuoral session. Call it when they sign out. |
| `sessionId` | The current session ID. |

Sessions are kept between app launches and renewed after 30 days. If Cuoral can't be reached, the SDK keeps working with the saved session instead of stopping your app.

`CuoralNavigationObserver`, the older name for `CuoralNavigatorObserver`, still works.

## Troubleshooting

**The chat doesn't open**
Check your public key in **Configurations → Widget Integration**.

**Nothing shows up in analytics**
- Check that Customer Intelligence is turned on for your organization.
- Check that you call `Cuoral.instance.initialize` once, before `runApp`.
- Events are sent every 2 seconds, so wait a moment, or call `flush()`.

**The Tickets tab doesn't show for a signed-in customer**
- Check that you've created your identity secret in **Developer → Identity verification**.
- Check that the token's email matches the `email` you pass, apart from upper and lower case.
- Check that the token hasn't expired. See [Keep the token fresh](#4-keep-the-token-fresh).
- Check that the token was signed with your current secret. Rotating the secret makes older tokens stop working.
- Check that you pass the customer's email and at least one name.

## More

- [Package on pub.dev](https://pub.dev/packages/cuoral_flutter)
- [Cuoral](https://cuoral.com)
