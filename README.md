# Calendar Blocker

A macOS menu bar app that copies the events you select to your other calendars. It uses the accounts in Apple Calendar.

| Mode | The copy contains |
|---|---|
| Off | No copy |
| Busy | The title "Busy", the time, and a reference code |
| Details | Title, time, location, notes, link, and guest names as text, and a reference code |

## Install

```sh
make cert       # once
make reinstall
```

## Use

1. Select an event and set a mode for each target calendar.
2. The first time you select Details for a calendar, confirm that it can receive event details.
3. Click "Save as preset" to use the same modes for other events from that calendar.
4. Click the calendar button to see the whole week. The icons on an event show where its copies are.
5. Click the highlight button to mark events that miss copies. A solid border means no copies, and a dashed border means that some are missing.
6. In Settings, change the order of the calendars, hide calendars or declined events, or turn off Details.

## Behavior

- Copies follow their original while the app runs. The app never changes an original.
- The random reference code in the notes (`Ref: cb-...`) lets the app recognize its own copies.
- When you turn off Details for a calendar, the app changes its Details copies from the past year to Busy.
- When an original disappears, the app deletes its copies after 10 minutes.
- When you delete a copy by hand, the app does not create it again.
- For a repeating event, select "This event" or "All events". With "All events", the app copies the next 90 days and adds later occurrences while it runs.
- One occurrence can have its own mode. A later change to "All events" replaces it.
- When you hide declined events, "All events" does not copy declined occurrences. Existing copies stay, and their event stays visible.
- The highlight ignores past events, declined events, all-day events, and hidden calendars.
- The app keeps its data in `~/Library/Application Support/CalendarBlocker/state.json`. Without this file, copies stop following their originals.
