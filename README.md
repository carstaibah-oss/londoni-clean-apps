# Londoni Clean – native Android apps

One Flutter code base, three apps (build flavors):

| Flavor  | App name      | Package                      |
|---------|---------------|------------------------------|
| manager | Clean Manager | uk.co.londoni.clean.manager  |
| cleaner | Cleaner       | uk.co.londoni.clean.cleaner  |
| book    | Book Clean    | uk.co.londoni.clean.book     |

Data: Londoni Clean REST API (`/wp-json/lc/v1`) on clean.londoni.co.uk. Staff log in with phone + password
(`/tlogin`) or a one-time WhatsApp link (`/in/<code>` opens the app, `/tin`) and get a bearer token.

Build: every push to `main` builds the 3 APKs on GitHub Actions and publishes them as a Release.
Signing key: secrets `LC_KEYSTORE_B64` + `LC_KEY_PASS` (alias `londoniclean`).

Local: `flutter build apk --flavor cleaner`.
