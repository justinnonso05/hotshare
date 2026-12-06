# Android Release Keystore Guide

Android requires every in-app APK update to be signed with the **same release keystore** as the installed app.

## Setup
1. Generate a persistent keystore outside git (or in `android/app/release-keystore.jks`, which is gitignored):
   ```powershell
   keytool -genkey -v -keystore android/app/release-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias hotshare
   ```
2. Create `android/key.properties` (gitignored):
   ```properties
   storePassword=YOUR_STORE_PASSWORD
   keyPassword=YOUR_KEY_PASSWORD
   keyAlias=hotshare
   storeFile=release-keystore.jks
   ```
3. **Back up** `release-keystore.jks` and `key.properties` in a secure password manager or encrypted drive. Never commit them to Git.
