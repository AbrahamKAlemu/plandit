# Contact import: design (not built)

Status: proposal, December 2, 2026. Owner: Eldad. **Needs the team's yes before any code**, because
it adds a new kind of personal data (other people's phone numbers and emails) and a new iOS
permission.

## What it's for

Friends (Profile → Friends) works today with a username search and invite links. Contact import
answers "which of my contacts are already on Plandit?" in one tap, so a new student can add the
friends they actually plan with without asking each one for a username.

Guardrail: this is still a planner, not a social feed. Matches become *suggested friend requests*
the person sends themselves. Nothing is posted, and nobody is told you imported your contacts.

## Flow

1. Profile → Friends shows a card: **Find friends from your contacts**, with one line: "Plandit
   checks which of your contacts use it. Your contacts are never stored."
2. Tapping it shows our own explainer sheet first (what happens, what's stored, how to undo), then
   the system prompt (`CNContactStore.requestAccess(for: .contacts)`). On iOS 18+, the system lets
   people share only some contacts (limited access). We support that and say so.
3. If they say no, the card changes to "Contacts are off. You can still find friends by username or
   send your invite link," with a link to Settings. We never ask again on our own.
4. On yes, the app reads phone numbers and emails on the phone, normalizes them, hashes them (see
   below) and sends only the hashes. The server answers with the accounts that match.
5. Results: "On Plandit" (first name and username, each with **Add**) and nothing else. The app
   doesn't list contacts who aren't on Plandit, and doesn't offer to text them (that would be a
   growth hack, and it's out of scope).
6. The match runs only when the person opens the card. There's no background sync and no "new
   contact joined" notification.

## Matching with hashes

- **On the phone:** phone numbers go to E.164 (`+15551234567`, using the phone's region for
  numbers without a country code). Emails are trimmed and lowercased. Each value becomes
  `HMAC-SHA256(key, value)`, where `key` is a per-request random salt the server issues
  (`POST /api/friends/contacts/salt`, valid 5 minutes).
- **On the server:** we'd need a hash of each account's *verified* email (and phone number, if we
  ever collect one) under the same per-request salt. Plain hashes of phone numbers can be reversed
  by trying every number, so salting per request plus rate limits is the minimum. Even then, hashing
  a small space like phone numbers isn't real anonymity. The copy must not say "anonymous".
- **Limits:** at most 1,000 values per request and 3 requests per day per account. The salt is
  deleted after the request, and the hashes are never written to the database or the logs.
- **Who can match:** only accounts that opt in ("Let people who have my email find me", default
  **off** at first). Without this, anyone who has your email could confirm you use Plandit.

## What gets stored

| Data | Stored? |
|---|---|
| The person's contacts (names, numbers, emails) | **No.** Read on the phone, hashed, discarded. |
| Hashes sent for matching | **No.** Used in memory for the one request. |
| The per-request salt | Up to 5 minutes, then deleted. |
| The opt-in "findable by email" setting | Yes, on the account. |
| Matches | No. Only friend requests the person chooses to send (already covered). |

## Changes this would need (owners, not done here)

- **Backend `core` (Abraham):** a "findable by email" flag on the profile, plus access to each
  account's verified email for matching. The email lives in Supabase Auth and the `Profile` row.
  That's a change to the profile tables, so it's his call.
- **Backend `friends` (mine):** the salt and match endpoints, with rate limits.
- **iOS:** `NSContactsUsageDescription` in Info.plist, the explainer sheet, and the matching client.
- **App Store privacy answers:** add "Contacts: used for app functionality, not linked, not
  stored". The privacy nutrition label in App Store Connect needs updating (Abraham).
- **Privacy Policy:** a new paragraph (draft below), and the "What stays on your phone" section.

## Privacy Policy draft

> **Finding friends from your contacts.** If you choose to, Plandit reads the phone numbers and
> email addresses in your contacts on your phone, scrambles them and sends the scrambled values to
> our server, which checks them against people on Plandit who've chosen to be findable by email.
> We don't store your contacts or the scrambled values, and we don't contact anyone in them. You
> can turn off contact access any time in your iPhone's Settings.

## Open questions for the team

1. Do we want this at all, now? Username search and invite links may be enough for a class
   project, and this is the most sensitive data Plandit would touch.
2. Findable by email: default off (safest, fewer matches) or on with a clear notice?
3. Phone numbers: we don't collect them, so only emails would match. Is that useful enough?
4. Who reviews the privacy wording? Ideally someone outside the build, before App Review sees it.
