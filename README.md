# Calendar Blocker

A macOS menu bar app that copies the events you select to your other calendars. It uses the accounts in Apple Calendar.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/week-dark.png"><img src="docs/week-light.png" alt="The week window with events from four calendars" width="100%"></picture>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/events-dark.png"><img src="docs/events-light.png" alt="The list of upcoming events in the menu bar" width="49%"></picture>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/inbox-dark.png"><img src="docs/inbox-light.png" alt="The inbox with the copy modes for a new event" width="49%"></picture>

| Mode | The copy contains |
|---|---|
| Off | No copy |
| Busy | The title "Busy", the time, and a reference code |
| Details | Title, time, location, notes, link, and guest names as text, and a reference code |

## Install

You need macOS 15 or later.

```sh
brew install --cask janosmiko/tap/calendar-blocker
```

The app has no Apple notarization, so macOS blocks the first start. Approve it once:

1. Open Calendar Blocker, and close the warning.
2. In System Settings, open "Privacy & Security" and click "Open Anyway".
3. Allow full calendar access when macOS asks.

### Build from source

You need Xcode 27 or later and OpenSSL 3 (`brew install openssl@3`).

```sh
git clone https://github.com/janosmiko/calendar-blocker.git
cd calendar-blocker
make cert       # once
make reinstall
```

`make cert` creates a self-signed certificate in your login keychain and trusts it for code signing. With it, macOS keeps the calendar access after each build.

`make reinstall` installs the app in `~/Applications` and opens it.

## Privacy

The app makes no network requests. macOS syncs the copies to your calendar accounts. A Details copy shows the event to everyone who can see the target calendar.

## Use

1. Select an event and set a mode for each target calendar.
2. In Settings, turn on "Personal" for the calendars that receive event details without a warning.
3. Click "Save as preset" to use the same modes for other events from that calendar.
4. Click the calendar button to see the whole week. Scroll to the sides to move by days. Pinch, or hold ⌘ and scroll, to zoom the hours. The week stops at the start of a day and an hour. The icons on an event show where its copies are.
5. Click the highlight button to mark events that miss copies. "Not blocked" means no copies, and "Partly blocked" means that some are missing.
6. For an invitation, click Accept, Maybe, or Decline. The organizer can see your reply.
7. Open the Inbox in the menu bar or in the week window to see the new events that have no copy. Block an event, or click "Ignore" to remove it from the list.
8. In Settings, change the order of the calendars, hide calendars or declined events, or change which ones are personal.

## Behavior

- Copies follow their original while the app runs. The app changes only your reply in an original, and only when you click a reply button.
- The random reference code in the notes (`Ref: cb-...`) lets the app recognize its own copies.
- For a calendar that is not personal, the app shows a warning each time you select Details. Your confirmation covers only that event or series.
- A Details copy shows the code of a Google Meet room, not the link. With the link, Google gives the copy its own room and sends you an email.
- A preset copies only Busy to a calendar that is not personal.
- When you turn off "Personal" for a calendar, the app changes its Details copies from the past year to Busy.
- The app makes at most 20 automatic changes per minute, because Google refuses faster ones. A daily series in four calendars takes about 18 minutes.
- When a copy changes in its calendar, the app corrects it at most once per day, and not in the first hour after it wrote the copy.
- When an original disappears, the app deletes its copies after 10 minutes.
- When you delete a copy by hand, the app does not create it again.
- For a repeating event, select "This event" or "All events". With "All events", the app copies the next 90 days and adds later occurrences while it runs.
- One occurrence can have its own mode. A later change to "All events" replaces it.
- When you hide declined events, "All events" does not copy declined occurrences. Existing copies stay, and their event stays visible.
- The highlight ignores past events, declined events, all-day events, and hidden calendars.
- A declined event keeps its copies until you turn them off.
- Replies use an internal part of macOS, because EventKit has no public function for them. A macOS update can break them.
- When a new invitation arrives, a notification reminds you to block it. "Apply preset" blocks it at once, and for a repeating event it blocks the whole series.
- The inbox shows a repeating event once, and "All events" is the default there. The menu bar icon shows the number of events in the inbox.
- The inbox and the reminders skip all-day events, declined events, hidden calendars, and events that were there when the app first saw the calendar.
- In Settings, the "Tokyo Night" theme follows the light and dark mode of macOS, and "Tokyo Night Storm" is always dark. Calendars keep their own colors in every theme.
- The app keeps its data in `~/Library/Application Support/CalendarBlocker/state.json`. Without this file, copies stop following their originals.

## Development

Run `make help` to see all targets. `make test` runs the tests, and `make screenshots` draws the images above from invented events.

To release a version, push a tag such as `v0.2.0`. GitHub Actions signs the app, publishes it, and updates the Homebrew cask.

## License

[MIT](LICENSE)
