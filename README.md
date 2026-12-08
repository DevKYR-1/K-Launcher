<div align="center">

# K-Launcher

### Minecraft: Java Edition on Android

**A modern Android launcher with an electric-blue and cyan identity.**

[![Android CI](https://github.com/DevKYR-1/K-Launcher/actions/workflows/android.yml/badge.svg?branch=v3_openjdk)](https://github.com/DevKYR-1/K-Launcher/actions/workflows/android.yml)
[![Platform](https://img.shields.io/badge/platform-Android-3DDC84?logo=android&logoColor=white)](#)
[![Language](https://img.shields.io/badge/language-Java-orange?logo=openjdk&logoColor=white)](#)
[![License](https://img.shields.io/badge/license-LGPL--3.0-blue)](LICENSE)

[**Source Code**](https://github.com/DevKYR-1/K-Launcher) · [**Report a Bug**](https://github.com/DevKYR-1/K-Launcher/issues) · [**Builds & Actions**](https://github.com/DevKYR-1/K-Launcher/actions)

</div>

---

## ✦ About

**K-Launcher** is an Android launcher project built around the PojavLauncher codebase. Its goal is to provide a practical way to run **Minecraft: Java Edition** on supported Android devices, with a refreshed interface and a distinct K-Projects visual identity.

The project combines the underlying Java-on-Android launcher infrastructure with a deep-navy interface, electric-blue and cyan accents, configurable touch controls and launcher utilities.

> K-Launcher is an independent community project. It is not an official Minecraft, Mojang, Microsoft, or PojavLauncherTeam product.

## ✨ Highlights

| Area | Details |
|---|---|
| **Launcher interface** | Deep-navy surfaces with electric-blue and cyan accents |
| **Minecraft versions** | Version selection through the launcher |
| **Java runtimes** | Runtime management and Java-version compatibility |
| **Graphics** | Available renderer options include GL4ES, Zink and LTW |
| **Touch controls** | Customizable on-screen controls and button mappings |
| **Launcher utilities** | Profile editing, file access, log sharing and JAR execution |
| **Build automation** | GitHub Actions workflow for Android APK builds |

*Feature availability depends on the device, Minecraft version, installed runtime and project build.*

## 🎨 Visual identity

K-Launcher uses a deep-navy interface palette with electric-blue and cyan accents.

| Color | Hex |
|---|---|
| Background | `#050B1C` |
| Surface | `#0D1830` |
| Electric blue | `#008CFF` |
| Cyan | `#00E5E5` |
| Primary text | `#F7F7FF` |

## 📱 Compatibility

- **Platform:** Android
- **Minimum Android version:** Android 5.0 (API 21), as declared by the application module
- **Target SDK:** Android 14 (API 34) in the current build configuration
- **Architecture and performance:** Depend on the Android device, graphics driver, renderer and selected Minecraft version

A compatible device does not guarantee that every Minecraft version or renderer will work. Available RAM, GPU support and Java runtime compatibility can affect startup and gameplay.

### Java runtime setup

K-Launcher can download compatible Java runtimes on demand from its Runtime Manager:

| Java runtime | Intended Minecraft compatibility |
|---|---|
| Java 8 | Legacy releases that require Java 8 |
| Java 17 | Releases that require Java 17 |
| Java 21 | Releases that require Java 21 |
| Java 25 | Releases that require Java 25 |

The available runtime choices depend on the device CPU architecture. Java 21 and Java 25 are not offered on 32-bit x86 devices. An internet connection is required the first time a missing runtime is downloaded. After installation, the runtime is stored locally and can be selected in the Runtime Manager.

Runtime downloads are supplied by the upstream Android OpenJDK build project. They are separate from Minecraft game files and remain subject to their respective upstream licenses.

## 🚀 Getting started

### Download a build

1. Open the [GitHub Actions page](https://github.com/DevKYR-1/K-Launcher/actions).
2. Select a successful **Android CI** run.
3. Open its **Artifacts** section.
4. Download the available `app-debug` artifact.
5. Install the APK on a compatible Android device.

The APK of the last run that passed the emulator startup test is also attached to the [`k-launcher-latest` pre-release](https://github.com/DevKYR-1/K-Launcher/releases/tag/k-launcher-latest).

Debug artifacts are development builds. They are not a stable release or a Play Store distribution.

### Build from source

**Requirements**
- Git
- JDK 17 and JDK 21
- Android SDK and NDK versions compatible with the project
- Internet access to download Gradle dependencies and required build components

**Clone the repository**

```bash
git clone --branch v3_openjdk --recurse-submodules https://github.com/DevKYR-1/K-Launcher.git
cd K-Launcher
```

**Build the debug APK**

```bash
./gradlew :app_pojavlauncher:assembleDebug
```

The generated APK is normally located at:

```text
app_pojavlauncher/build/outputs/apk/debug/
```

The GitHub Actions workflow downloads the LTW dependency before building. Java runtimes are fetched on demand by K-Launcher for the selected Minecraft version and device architecture; they are not bundled in the debug APK. Local builds may require the same Gradle and Android SDK dependencies as the CI build.

## 🧭 Project structure

| Module / path | Purpose |
|---|---|
| `app_pojavlauncher/` | Android launcher application |
| `jre_lwjgl3glfw/` | LWJGL-related Java runtime integration |
| `arc_dns_injector/` | DNS injector module |
| `forge_installer/` | Forge installer module |
| `.github/workflows/android.yml` | Automated Android build workflow |

## 🛠️ Development

Contributions, bug reports and practical suggestions are welcome.

When reporting a problem, include:
- Device model and Android version
- Minecraft version
- Selected Java runtime
- Selected renderer
- Steps to reproduce the issue
- Relevant launcher or game logs (remove personal information first)

Please check existing [issues](https://github.com/DevKYR-1/K-Launcher/issues) before opening a new report.

## ⚠️ Important notes

- K-Launcher is a work in progress. Features, compatibility and interface details may change.
- Minecraft: Java Edition and its assets are not included in this repository. Use game files and accounts you are authorized to access.
- Do not share account credentials, access tokens, private logs or other sensitive information in issues.
- Renderer and runtime support can vary significantly between devices.
- **Local and Microsoft accounts:** a Local account can start Minecraft versions that are already installed, but it cannot download game files. This is the launcher's licence rule and it is not bypassed. Sign in once with a Microsoft account that owns Minecraft: Java Edition and press Play to download a version; after that, a Local account can play that installed version offline. Pressing Play with a Local account on a version that is not installed shows a message that explains this (technical details go to `launcher-log.txt`).
- **Bug reports:** *Share logs* creates one file (`K-Launcher-report.txt`) with the device, settings, launcher log and the end of the game log. Tokens and passwords are replaced by `[hidden]` before the file is written; still look it over before posting it.
- The debug build installs as `net.kdt.pojavlaunch.debug`, next to an official PojavLauncher, and does not share its data.
- Every CI run installs the debug APK in an Android emulator and checks that K-Launcher starts without crashing. This checks the launcher screens only: Microsoft login, game downloads and starting Minecraft are not covered, and an emulator is not a real phone. See [`NOTICE-K-Launcher.md`](./NOTICE-K-Launcher.md) for the list of download/account/CI changes.
- This repository's license and third-party component licenses must be respected when redistributing modified builds.

## 📜 License & acknowledgements

K-Launcher is distributed under the **GNU Lesser General Public License v3.0 (LGPL-3.0)** as indicated by the repository's license file. Some bundled or downloaded components may have their own licenses and attribution requirements; review those before redistribution.

This project builds on work from the **PojavLauncher** project and its contributors. Runtime download and management changes also draw on the LGPL-3.0-licensed [Amethyst-Android](https://github.com/AngelAuraMC/Amethyst-Android) codebase. We acknowledge the upstream developers and the open-source projects that make this work possible.

---

<div align="center">

**K-Launcher · A K-Projects initiative**

*Built for the Java Edition experience on Android.*

[Back to top](#k-launcher)

</div>

---

<div align="center">

**📥 Download the debug APK / Debug APK'yı indir**

[K-Launcher-debug.apk](https://github.com/DevKYR-1/K-Launcher/releases/download/k-launcher-latest/K-Launcher-debug.apk) · [Release page / Release sayfası](https://github.com/DevKYR-1/K-Launcher/releases/tag/k-launcher-latest)

</div>
