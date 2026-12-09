# calsync

Put today's calendar meetings at the top of your [Taskwarrior](https://taskwarrior.org) list.

calsync reads your calendars (Outlook/Teams, Google, or anything that publishes an iCal/ICS link) and turns each of today's meetings into a task. Run `task` in the morning and your meetings are right there, in order, above everything else:

```
ID  Tag           S     Due    Until  Description                         Urg
 4  meeting work  2h    59min  2h      6:46 PM Thesis meeting w/ advisor   110
 5  meeting work  2h    1h     2h      6:51 PM Project sync                110
 3  meeting work  6h    6h     6h     11:50 PM Weekly lab standup          110
 1                      6h            regular task                        8.68
```

Each meeting task disappears 30 minutes after the meeting ends.

## How it works

For every meeting that **starts today**, calsync creates a task:

| Field | Value | Why |
|---|---|---|
| description | `10:30 AM Weekly lab standup` | time first, 12-hour clock |
| tags | `+meeting` plus any tags you set per calendar | e.g. `+work` for your work calendar |
| due | meeting start | sorts meetings by time and shows a countdown |
| until | meeting end + 30 min | Taskwarrior hides the task after this |
| scheduled | meeting end + 30 min | Prevents more urgent tasks nag |

The installer sets `urgency.user.tag.meeting.coefficient=100`, so meetings sort above everything else in the default report.

Rules:

- **Same meeting on several calendars** (same title and start time, ignoring case and punctuation) becomes **one** task.
- **Done stays done.** A meeting task you complete or delete is never recreated.
- **Moved or cancelled** meetings are updated or removed on the next run. If only the end time changes, the task is updated in place and keeps your annotations. A new start time or title makes a new task.
- **Leftovers** from earlier days are deleted as a safety net.
- **If any feed fails to load**, nothing is removed that run, so a network problem can't wipe your meetings.
- **Recurring meetings** are expanded properly, including Outlook's Windows time zone names.

calsync only **reads** your calendars. Nothing you do in Taskwarrior changes them.

## Requirements

- Linux with systemd (for the hourly timer)
- Python 3.11 or newer
- Taskwarrior (built for 3.x; also tested with 2.6)

## Install

```sh
git clone <this repo> calsync
cd calsync
./install.sh
```

If you already sync Taskwarrior some other way (your own timer, a hook, manual `task sync`), leave out the sync step:

```sh
./install.sh --no-sync
```

Run `./install.sh --help` for the full list of what goes where. In short:

| Path | What |
|---|---|
| `~/.local/bin/calsync` | the script |
| `~/.local/share/calsync/venv/` | private Python environment (`icalendar`, `recurring-ical-events`) |
| `~/.config/calsync/config.toml` | your config, created once and never overwritten |
| `~/.config/systemd/user/calsync.service` | runs `calsync`, then `task sync` unless you used `--no-sync` |
| `~/.config/systemd/user/calsync.timer` | runs the service hourly and 2 minutes after login |
| `~/.taskrc` | four settings, added with `task config` (see below) |

Make sure `~/.local/bin` is on your `PATH`.

To upgrade, `git pull` and run `./install.sh` again. Your config is kept. Rerunning with or without `--no-sync` switches the sync step off or on.

## Configure

Edit `~/.config/calsync/config.toml`. The file is created with permissions `600`. Keep it that way: **each ICS link works like a password**, since anyone who has it can read that calendar.

### 1. Add your calendar links

Any iCAL (ICS) link works. Make sure it shows all details such as title and invitees.

**Outlook / Teams (Microsoft 365):** Outlook on the web → Settings → Calendar → Shared calendars → *Publish a calendar*. Choose **"Can view all details"** (lower levels leave out meeting titles), then copy the **ICS** link. Some organizations turn publishing off. If you don't see the option, ask your IT department.

**Google Calendar:** Settings → *Settings for my calendars* → your calendar → *Integrate calendar* → **Secret address in iCal format**.

```toml
[[feed]]
name = "outlook"
url = "https://outlook.office365.com/owa/calendar/.../calendar.ics"
tags = ["meeting", "work"]

[[feed]]
name = "google"
url = "https://calendar.google.com/calendar/ical/.../basic.ics"
tags = ["meeting"]
```

When a meeting is on several calendars, its title comes from the first feed listed, and it gets the tags of all of them.

### 2. Add your email addresses

These are used to skip invites you declined. List every address you might appear as, then check them against your feeds:

```sh
calsync --emails
```

```
outlook: most common attendee addresses (yours should be near the top)
     42  you@work.example  <- in your config
      7  colleague@work.example
```

### 3. Choose what to skip

```toml
[exclude]
all_day  = true        # holidays, OOO, deadlines
free     = true        # events shown as "free"
declined = true        # invites you declined
marker   = "[notask]"  # put this in any event's title or description to skip it

titles = [             # regular expressions matched against the title
  '(?i)^lunch\b',
  '(?i)focus time',
  '(?i)\bOOO\b',
  '(?i)^cancel+ed:',
]
```

Invites you haven't answered yet, and tentative ones, are included. Events you organized are always included.

### 4. Test, then start the timer

```sh
calsync --dry-run -v                     # preview today, with skipped events and why
calsync --date 2026-12-14 -v             # preview another day (never changes anything)
calsync                                  # import for real
systemctl --user enable --now calsync.timer
```

## Usage

```
calsync              import today's meetings
calsync --dry-run    show what would change, change nothing
calsync --verbose    also list skipped events and why
calsync --date DATE  preview another day (YYYY-MM-DD); implies --dry-run
calsync --emails     list the attendee addresses your feeds use
```

To import and sync right away, the same way the timer does:

```sh
systemctl --user start calsync.service
```

## Taskwarrior settings

The installer adds these with `task config`:

```
uda.calkey.type=string                     # hidden field linking a task to its calendar event
uda.calkey.label=Cal key
urgency.user.tag.meeting.coefficient=100   # meetings at the top
color.tag.meeting=color117                 # light blue, overrides due-date colors
```

Change the color to suit your theme. Tag colors take precedence over due colors by default, so meetings won't show up in your "due today" red.

Optional extras:

```sh
# a report with just today's meetings
task config report.meetings.filter  "status:pending +meeting"
task config report.meetings.columns "id,description"
task config report.meetings.sort    "due+"

# hide meetings when you're in a "home" context
task config context.home.read "-meeting"
```

## The systemd units

Both units are **user** units in `~/.config/systemd/user/`, so they run as you, need no root, and stop when you log out.

```sh
systemctl --user list-timers calsync.timer   # when is the next run?
journalctl --user -u calsync.service -n 30   # what happened on recent runs?
systemctl --user disable --now calsync.timer # stop running automatically
```

To keep it running while you're logged out: `loginctl enable-linger $USER`.

## Why not syncall?

[syncall](https://github.com/bergercookie/syncall) is great for putting your
*tasks* on your *calendar*. calsync does the opposite: it puts today's
*meetings* in your task list. syncall is great if you want bidirectional support - this is just a bit different!

- **Read-only.** syncall syncs both ways, so completing or deleting a task can
  change or delete the real meeting. calsync never writes to your calendars.
- **Works with Outlook/Teams.** syncall covers Google and CalDAV. calsync works
  with any calendar that publishes an ICS link.
- **Short-lived.** Only today's meetings are imported, and each one disappears
  after it ends.
- **No OAuth setup.** You only need your calendar's ICS link.

## Troubleshooting

**A meeting is missing.** Run `calsync --dry-run -v`. Every skipped event is listed with the reason. Check that the meeting really is today (Outlook's date picker makes it easy to land on next week), and use `--date` to look at other days.

**"could not read feed".** The link is wrong or expired, or you're offline. Paste the link into a browser to check. Published Outlook calendars can also take a few minutes to pick up edits.

**"no attendees in this feed".** The calendar is published at a level that hides details. Republish it with "Can view all details".

**Meeting titles show as "Busy".** Same cause as above.

**Meetings show up on another device you sync with.** Expected: they're normal tasks. Filter them out there with `-meeting`, or tag them per calendar and use a context.

## Uninstall

```sh
systemctl --user disable --now calsync.timer
rm ~/.config/systemd/user/calsync.{service,timer}
systemctl --user daemon-reload
rm -r ~/.local/bin/calsync ~/.local/share/calsync
rm -r ~/.config/calsync        # your config, including your ICS links
```

To remove the Taskwarrior settings, run `task config <name>` with no value for each one listed above. Existing meeting tasks can be removed with `task +meeting calkey.any: delete`.

## Privacy

- ICS links are secrets. Don't commit your `config.toml`. This repo's `.gitignore` excludes it.
- Meeting titles become task descriptions, so they go wherever your Taskwarrior data goes, including your sync server.

## License

Published under the MIT License.

