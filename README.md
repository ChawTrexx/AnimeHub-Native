# AnimeHub Native APK (Flutter)

Native Android app for AnimeHub. Same UI, same Supabase backend, no website WebView.

## Build APK (GitHub Actions)

1. Push this repo to GitHub
2. Go to **Actions** tab → **Build AnimeHub APK** → **Run workflow**
3. Download **AnimeHub-APK** artifact

## Local build

```bash
flutter pub get
flutter build apk --release
# APK: build/app/outputs/flutter-apk/app-release.apk
