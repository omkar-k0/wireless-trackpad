# Wireless Trackpad

An iPhone app and a Mac app that together let an iPhone act as a trackpad for a
Mac on the same home Wi-Fi.

## Language

### The product

**Wireless Trackpad**:
The product as a whole: the Mac app and the iPhone app used together.
_Avoid_: Trackpad (on its own), WTrackpad, the app

**Mac app**:
The menu-bar app on the Mac that accepts a paired phone and moves the pointer.
Its name on the Mac is Wireless Trackpad.
_Avoid_: server, host, the receiver (outside the code)

**iPhone app**:
The app on the phone that turns touches on the pad into pointer input. Its name
on the home screen is Trackpad, used only where someone looks for its icon.
_Avoid_: client, remote, controller

### Using it

**Pad**:
The touch surface in the iPhone app that a person drags, taps and scrolls on.
_Avoid_: touchpad, canvas, surface (on its own)

**Gesture**:
A touch on the pad that the Mac app turns into a pointer move, a click or a
scroll.
_Avoid_: command, input event

**Pairing**:
The one-time step where the phone scans the Mac app's QR code and the person
clicks Allow, after which the Mac app accepts that phone.
_Avoid_: linking, registering, connecting (for the first time)

**Theme**:
A named set of colours for the pad, such as Graphite or Midnight.
_Avoid_: skin, style

### The project page

**Project page**:
The public web page that explains Wireless Trackpad and offers the download.
_Avoid_: website, landing page, homepage

**Download**:
The zip holding the Mac app, served by the project page with its size and
SHA-256 printed beside it.
_Avoid_: installer, DMG, release

**Pad demo**:
The drawn phone and Mac screen on the project page that a visitor drags on to
see what each gesture does. It only imitates the apps; nothing is sent anywhere.
_Avoid_: simulator, live demo
