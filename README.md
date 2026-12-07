# WA Send Desk

**WA Send Desk** is a private, single-operator Flutter Android utility for managing consented WhatsApp outreach directly through your **Evolution API** server over HTTPS.

## Features

- **Contacts (India)**: Add a contact with just a name and a 10-digit Indian mobile (stored as `+91…`). **Check on WhatsApp** verifies one saved number at a time. Contacts can be marked *Don't message* and are then always skipped.
- **CSV import**: two columns, `name,mobile` (header optional). See [samples/sample_contacts.csv](samples/sample_contacts.csv).
- **Groups**: local broadcast lists. Add saved contacts or numbers from your live WhatsApp chats, then send to the whole group from Compose or a Campaign.
- **Live WhatsApp chats**: the Chats tab lists every chat on the connected number and opens its message history (read-only). Imported `.txt` exports are in the second tab.
- **Compose**: Text, Banner + Text, Poster + Text (image up to 5 MB with caption), or Template. Sends start only on **Confirm & Send**.
- **Campaigns**: text/banner/poster to one number, many numbers or a group, **now or at a scheduled time**. Runs in the background via Android WorkManager (8-minute chunks that resume automatically, 3–7 s gap between messages) and from an in-app timer while the app is open. Stop/cancel at any time.
- **Synthetic test numbers**: demo-only, never checked against WhatsApp and blocked from sending.

---

## Evolution API Setup

Open **Settings → Update URL & API Key** (or **Connect Evolution API** on first launch) and enter:

1. **API Base URL**: Your Evolution API server URL (e.g. `https://your-evolution-server.up.railway.app`).
2. **API Key**: Your Evolution API key (`apikey` header). Stored in Android secure storage only.
3. **Instance Name**: Your connected WhatsApp instance name (tap **Load** to fetch available instances from `GET /instance/fetchInstances`, or type it manually).

Tap **Verify connection** to run a read-only `GET /instance/connectionState/{instance}` check. Verification never sends a message.

---

## Endpoints Used

- `GET /instance/fetchInstances` — List available instances
- `GET /instance/connectionState/{instance}` — Verify instance connection state
- `GET /template/find/{instance}` — Fetch templates for the instance
- `POST /message/sendText/{instance}` — Send personalized text messages
- `POST /message/sendMedia/{instance}` — Send banner/poster images with caption (base64)
- `POST /message/sendTemplate/{instance}` — Send template messages
- `POST /chat/findChats/{instance}` — List live chats
- `POST /chat/findMessages/{instance}` — Chat history (paged)
- `POST /chat/findContacts/{instance}` — Contact names for the chat list
- `POST /chat/whatsappNumbers/{instance}` — Check one saved contact on WhatsApp

---

## Sample Fixtures

Fictional sample data is included in `samples/`:
- [sample_contacts.csv](samples/sample_contacts.csv)
- [sample_chat_android.txt](samples/sample_chat_android.txt)
- [sample_chat_ios.txt](samples/sample_chat_ios.txt)

---

## Development & Verification

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
```
