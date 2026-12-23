# Changelog

Fork of [TheBoredTeam/boring.notch](https://github.com/TheBoredTeam/boring.notch), tracking upstream **2.7.3**.

Versions below number this fork's own line of work, independent of upstream's.
Newest first. Times are local (PDT).

---

## Unreleased

---

## 0.11.11 — 2026-12-24

### Changed

- **Lighter in the background.** With the notch closed, Chora checks Spotify every 10 seconds instead of twice a second, so it uses much less of your processor. It still checks right away when you play, pause, change songs or open the music page.

### Fixed

- **The calendar opens and closes smoothly.** Opening or closing the notch on the Calendar tab no longer lags, most noticeably in Week view.
- **Google events stay put.** Closing the notch while your Google events are loading no longer makes some of them disappear for a moment, and live updates keep going after a quick close and reopen.

## 0.11.10 — 2026-12-21

### Added

- **Tabs show their shortcut.** Rest the pointer on a tab at the top of the notch to see its name and the number key that opens it, like "Calendar (press 5)".

### Fixed

- **Undo works with an event open.** If you open an event or task right after a change, the Undo message now sits above it at the bottom left, so one click undoes the change. Before, the first click only closed the event.
- **"Not playing" instead of "Unknown".** With Spotify or Apple Music open and no song loaded, the player says Not playing instead of Unknown or a made-up placeholder song, and Chora no longer looks up lyrics while nothing is playing.

## 0.11.9 — 2026-12-17

### Added

- **Space bar expands the clipboard.** With the Clipboard tab open, press space with your pointer over the notch to see 10 items at once, and again to shrink it, the same as in the calendar.

---

## 0.11.8 — 2026-12-11

### Added

- **Clipboard history has an off switch.** Settings › General › Save clipboard history. When it's off, Chora doesn't save anything you copy. Items already saved stay until you delete them.

### Fixed

- **Invite links are safer.** Links in an event's notes only open web pages, email and phone numbers, so an invite from anyone can't open a file or another app on your Mac. The Join button only opens secure (https) links.
- **Updates are checked more strictly.** Chora now refuses an update list that isn't signed, as well as any download that isn't, so only real Chora updates can install.
- **Weather uses a rougher location.** The weather service gets your location to about a kilometer instead of about a hundred meters.
- **Files dropped on the shelf get safe names.** A name with slashes or other odd characters can't land outside the shelf's folder.

---

## 0.11.7 — 2026-12-11

### Fixed

- **Timed Google tasks look like they do in Google Calendar.** A task with a time now shows once, on the timeline at its time, with a circle you click to check it off. Before, it showed twice: once in the row at the top and once as a plain event you couldn't check off.
- **Invites no longer show Google's divider text.** The "-::~:~::~" block Google adds to invite notes is hidden, like in Google Calendar. The Join button still works.

---

## 0.11.6 — 2026-12-10

### Added

- **Space bar expands the calendar.** With the calendar open, press space anywhere on the notch to make it taller, and again to shrink it. It does nothing while you're typing in a box or an event is open.

---

## 0.11.5 — 2026-12-07

### Fixed

- **Undoing a new event takes it away for good.** An event you add and then undo no longer comes back for a minute or two while your Mac catches up.
- **A delete that doesn't go through says so.** If neither Google nor your Mac can delete an event, it comes back with "Couldn't delete that event" instead of staying hidden until Chora restarts.
- **Quitting right after a delete keeps it deleted.** If you quit before Google has answered, your Mac deletes the event too.

---

## 0.11.4 — 2026-12-07

### Added

- **Works with VoiceOver.** Every icon button in the notch now says what it does: the tabs, the music controls, the volume, lyrics, mirror and settings buttons, the timer controls, and the calendar's search, add and done buttons. Shuffle, repeat and the selected tab say whether they're on.
- **Volume sliders you can adjust without a mouse.** With VoiceOver, the main volume and each app's slider read out their level ("Spotify volume, 80%") and move with the usual swipes or arrow keys.
- **Clipboard with VoiceOver.** Each copied item can be copied again or deleted from VoiceOver's actions, without hunting for the trash button that only shows on hover.
- **Follows Reduce motion.** With Reduce motion on in System Settings › Accessibility › Display, the notch fades into place instead of springing open, and buttons and finished timers no longer bounce or pulse.

---

## 0.11.3 — 2026-12-06

### Added

- **Hide the notch for full-screen apps you choose.** In Settings › General › Full screen, pick "Hide for apps I choose" and add your games or apps. While one of them is full screen, the notch stays shut and won't open on hover, so the top of the screen belongs to the app. "Hide for all apps" and "Hide for media app only" now keep the notch shut the same way.
- **Quick switch for full-screen hiding.** Turn it on or off from the menu bar menu ("Hide Notch in Full Screen"), or set a shortcut for it in Settings › Shortcuts.

### Fixed

- **No more "Couldn't save the move."** Events on calendars you can't edit, like holidays, Canvas or a shared view-only calendar, can't be dragged, just like Google Calendar, and still open on click. An event just changed on your phone or the web can be moved right away, before your Mac syncs it.

---

## 0.11.2 — 2026-12-05

### Added

- **New events go straight to Google.** With Google connected, an event made in the new-event card or the + bar shows on Google within a second, and it can be dragged, edited or deleted right away, before your Mac's own sync catches up.
- **Pick how many days.** Click 4 Days again to choose 2, 3, 4 or 5 days. Chora remembers your choice, and the arrows step by that many days.
- **"Chora updated" notice.** After an update installs, the notch says which version you're on. Chora also checks for updates every 10 minutes.

### Changed

- **Deletes are instant on Google too**, with Undo putting the event back everywhere.
- **Colors match Google Calendar.** Events are filled with the same colors Google Calendar shows in dark mode, instead of a faint tint.
- **Switching views is instant.** Chora keeps the month around the day you're looking at loaded, so Day, 4 Days, Week and Month switch without a pause.
- **Tidier new-event card.** The calendar and color sit next to the title, and Save is at the bottom.

### Fixed

- **New events no longer vanish for a moment** right after you add them.
- **Day names line up** across the week header, whatever all-day events or tasks a day has.

## 0.11.1 — 2026-12-04

### Changed

- **Dragged events stay where you drop them.** The block moves to its new time the instant you let go and stays there while the move saves, instead of jumping back for a moment.

### Fixed

- **Moves save to Google reliably.** Chora finds the right event on Google even when your Mac's copy is behind, and when Google says requests are coming too fast it waits and tries again instead of dropping the move. If Google still won't take it, the header says so.
- **Undo puts Google back too**, so an undone move can't come back with the next sync.
- **No more doubled events.** Moving part of a repeating event no longer shows it twice while the change uploads, and an event whose copies on the Mac and Google don't share an id is matched up by title and time.
- **The "Not saving" warning only shows when a move really was undone by your Mac's sync**, and clicking it explains what to do.

## 0.11.0 — 2026-12-02

### Added

- **Live Google Calendar.** With Google connected in Settings, the Calendar tab reads your events straight from Google every few seconds while it's open. Changes, new events and deletes made on your phone or the web show up right away instead of waiting on the Mac's sync. Events Google has that the Mac hasn't caught up on yet can be opened but not dragged.
- **Moves reach Google in about a second.** Dragging an event sends the new time straight to Google too, ahead of the Mac's own upload.
- **Google's calendar colors.** With Google connected, each calendar shows in the same color it has on Google.

### Changed

- **Past hours aren't dimmed** on the day timeline any more.

### Fixed

- **A warning when changes aren't saving.** If your Mac's calendar account stops syncing (for example after Google signs the Mac out), a moved event used to snap back with no explanation. Chora now notices and says to re-add the account in Internet Accounts.

## 0.10.1 — 2026-11-25

### Changed

- **Defaults for new installs:** the notch closes the moment the cursor leaves (Close delay 0), the camera mirror is on, and the battery indicator is off. Existing settings are kept.

### Fixed

- **Copied passwords are no longer saved.** Clipboard history skips anything a password manager or another app marks as private.
- **Chora's own icon** shows in Settings and the welcome screen instead of the old boring.notch one.
- **Spotify album art loads over https**, and the plain-http exception is gone.
- **Safer shelf zips** for files whose names start with a dash.
- **Stronger protection for Chora itself:** the app is now built with macOS's hardened runtime, so other programs can't inject code into it and borrow its camera, calendar or audio access.

---

## 0.10.0 — 2026-11-25

### Added

- **Run up to 5 timers at once.** Pick a length and press play while another timer runs to start a second one. The list on the right shows each with its time left: click one to show it in the ring, or × to remove it (Undo brings it back). Each one rings when it ends, and the closed notch shows the one ending soonest, with +1 or +2 for the rest.
- **Stopwatch laps.** While the stopwatch runs, the flag button marks a lap. Laps list above the buttons, newest first, and the lap in progress counts live under the time.
- **Close delay.** Settings → General → Notch behavior has a slider for how long the notch stays open after the cursor leaves, from 0 to 3 seconds.

### Changed

- **Recent timer lengths have their own row**, and every length you start counts, presets included.
- **One play/pause button and a cancel button** replace play, stop and reset. Cancel removes the selected timer, or sets a paused stopwatch back to zero.
- **Switching between Timer and Stopwatch no longer resets either one**, so both can run together.

### Fixed

- **The visualizer keeps up when you switch output**, to AirPods or a speaker, or when a device disconnects. It used to go flat until the next song.
- **Scrolling the clipboard no longer closes the notch**, and its scroll pill shows and can be dragged.
- **Leaving the expanded clipboard shrinks the notch right away**, and the music player on Home no longer starts oversized and shrinks into place.

---

## 0.9.4 — 2026-11-25

### Added

- **Change an event's calendar and color while editing it.** Click Edit on an event: next to Cancel and Save are the calendar menu and, for Google events, the color dot. On a repeating event a new calendar moves the whole series, as on Google.
- **Undo more.** Picking a color, answering an invite, adding an event with guests, Meet or a color, and ticking off, editing or deleting a Google task all show in the bar at the bottom with Undo, and the undo reaches Google too.

### Changed

- **Saving an edit is instant.** The box closes the moment you click Save and the bar says what changed, while Google catches up in the background. If something doesn't go through, the bar says so and the change goes back.
- **Deleting a Google task waits until the undo bar goes away**, so Undo can still bring it back. If Chora quits first, the delete happens the next time it opens.
- **Color menus show each color's swatch.**

---

## 0.9.3 — 2026-11-24

### Added

- **Custom repeats.** In a new event's Repeat menu, choose Custom… to repeat every few days, weeks, months or years, on the weekdays you pick, until a date or for a set number of times.
- **A heads-up before events.** Five minutes before an event starts, its title and "in 5 min" show beside the closed notch for a few seconds. Turn it off in Settings › Calendar.
- **Copy and paste events.** Open an event and press ⌘C, then point at a time on any day and press ⌘V.
- **⌘Z undoes** the last change in the calendar, the same as the Undo button.
- **Google Tasks on every day.** Week shows each day's tasks under its date and Month inside each day. Done tasks stay, crossed out, the way Google Calendar shows them.
- **Edit Google Tasks.** Click a task's name to change its name, day and details, mark it done, delete it, or open it in Google.
- **Give a task a time.** Add a time in a task's box and it shows at that time in the day. Google Tasks keeps only the day, so the time stays in Chora on this Mac.

### Changed

- **Deleting a repeating event says how much went**: this event, this and following, or all events.
- **Undoing a delete is instant**, and tasks show the moment the calendar opens.
- **Chora follows your Mac's time zone** when it changes, for example after a flight.

---

## 0.9.2 — 2026-11-19

### Added

- **Sign in with Google in one click.** Settings › Connections now has a single Sign in with Google button for answering invites, guests and Meet links, event colors and Google Tasks. No more creating your own Google project and pasting codes. Google will say it hasn't verified Chora yet: click Advanced, then Go to Chora.
- **Add a calendar account from Chora.** Connections › Add account… opens Internet Accounts in System Settings, where you add Google, iCloud or Outlook. Their events show up in Chora without signing in to Chora at all.

### Fixed

- **The notch shows Spotify even when a browser tab holds Now Playing.** macOS can keep reporting a paused video in a browser while Spotify plays. Chora now also asks Spotify directly and shows whichever is actually playing. The first time, macOS asks to let Chora control Spotify.
- **The song time no longer sticks** at the old position when a song restarts while the notch is closed.
- **The menu bar icon comes back every time Chora opens**, so Settings is always within reach.

### Changed

- **Updates use Sparkle 2.9.6**, which includes its security fixes.

---

## 0.9.1 — 2026-11-18

### Changed

- **Your Google sign-in is kept in the Keychain.** Chora used to store it alongside its other settings. It moves over on its own the first time this version opens, so you stay signed in.
- **Chora only connects over secure links**, except to your Mac itself and to Spotify's album art, which Spotify still sends without one.

---

## 0.9.0 — 2026-11-17

### Added

- **4 Days, Week and Month.** Switch views from the calendar's header. Drag events between days in 4 Days and Week, and click a day's name to open it on its own.
- **Weather.** The temperature and any rain sit beside the date; click it for the next 12 hours and the week ahead. Week and Month show each day's too. It uses your location and the free Open-Meteo forecast, with no account.
- **Search.** Click the magnifying glass or press / to find events from a year back to a year ahead, by title, place or notes. Results are split into Upcoming and Past with a count for each; click one to open it in the notch.
- **Repeat and reminders.** New events can repeat daily, on weekdays, weekly, monthly or yearly, with a reminder from right at the start to a day before.
- **Duplicate.** Copy an event from its details.
- **Change an event's day and times**, or make it all-day, from Edit. For a repeating event, choose this event, this and following, or all.
- **Calendar shortcuts.** With the pointer over the calendar: the arrow keys or J and K move between days, T goes to today, C adds an event, D, X, W and M switch to Day, 4 Days, Week and Month, and / searches.
- **Number keys switch tabs.** With the pointer over the open notch, 1 to 5 open Home, Shelf, Clipboard, Timer and Calendar, and 6 to 9 press the buttons on the right.
- **More from Google Calendar.** Signed in with Google, answer invites with Yes, Maybe or No, add guests and a Google Meet link to new events, and give an event its own color. Already signed in? Use Sign in again in Settings → Google to allow calendar access.

### Changed

- **All-day events get their own row** under the date, so the header isn't squeezed, and they open in the notch instead of the Calendar app.
- **Resize events from the bottom edge**, like Google Calendar.
- **Switching days and views is smooth.** The new day loads first, then fades in.
- **The Today button is outlined**, like Google Calendar's.
- **The big calendar shrinks right away** when you switch to another tab.

### Fixed

- Deleting an event now closes its details.
- Keys reach the notch even when the pointer is pushed against the top of the screen.
- The bottom of the week view no longer gets cut off.

---

## 0.8.6 — 2026-11-16

### Added

- **Edit an event.** Click an event, then Edit, to change its title, location or description. Return saves, Escape cancels, and Undo puts it back.

### Changed

- **Updates install right away.** Chora checks every hour and now installs a new version as soon as it has downloaded, relaunching in a few seconds, instead of waiting for you to quit.

---

## 0.8.5 — 2026-11-16

### Added

- **Drag to create an event.** Press on an empty part of the calendar and drag to draw a new event, like Google Calendar. A box opens for the title, calendar, location and description. A single click makes a one-hour event.
- **Backspace to delete.** With an event's details open, press Backspace, then Return to confirm.

### Changed

- **The calendar remembers its size.** Expanded or normal, it stays that way when you switch tabs or close and reopen the notch.
- **A better grabber.** The pill for resizing the top-to-bottom day sits at the bottom edge, shows the up-down arrows only when you're on it, and works at any height.

### Fixed

- **Event notes from Google Calendar show as text**, not HTML code.

---

## 0.8.4 — 2026-11-16

### Added

- **Add an event by typing it.** Click + in the Calendar tab and type something like "Lunch with Sam 1pm" or "Gym tomorrow 6-7pm". A line underneath shows exactly what will be added before you press Return, and Undo takes it back.
- **More in event details.** A Join button for Google Meet, Zoom, Teams and Webex calls, who's coming and whether they've said yes, links in the notes you can click, and how long until it starts.

### Changed

- **The notch is more forgiving when your cursor slips out.** It now waits 2 seconds before closing, and stays open if you come back. Move well away from it and it closes right away.
- **Reopens where you left off.** Open the notch again within a minute and it's still on the tab you were using. After that it goes back to Home.
- **Smoother corners.** The notch's bottom corners curve more gently.
- **Easier to resize the calendar.** The grabber at the bottom of the top-to-bottom day is bigger and sits right at the edge.

---

## 0.8.3 — 2026-11-12

### Added

- **Calendar: the day top to bottom.** A new button next to expand switches the Calendar between the wide timeline and a day that runs down the notch, like a phone calendar. Events at the same time sit side by side. Drag an event's top or bottom edge to change when it starts or ends.
- **Calendar: drag the notch taller.** In the top-to-bottom view, drag the grabber on the notch's bottom edge to make the day as tall as you like. The expand button then shrinks it back to normal, and grows it again to the size you last dragged to.

### Changed

- **Lyrics are on by default.**

### Fixed

- **Resize arrows now really show.** The notch couldn't change the pointer while another app was in front, so the arrows and hand over calendar events never appeared and the app behind decided the pointer instead.
- **Calendar size after closing or switching tabs.** An expanded calendar no longer comes back cut off at the bottom.

---

## 0.8.2 — 2026-11-11

### Fixed

- **Resize arrows in the Calendar.** Hovering the left or right end of an event now shows the two-arrow cursor, and it stays while you drag. The middle shows a hand, closed while dragging.

---

## 0.8.1 — 2026-11-11

### Added

- **Calendar: undo.** After you move, resize or delete an event, a bar
  under the timeline says what changed, with an Undo button. Undo takes
  changes back one at a time, newest first, for as long as the Calendar
  tab is open. A deleted event comes back exactly as it was, guests and
  repeating events included.

### Fixed

- **A mouse wheel no longer closes the notch.** Scrolling with a mouse
  over the open notch used to close it. Only a trackpad swipe up does now.

---

## 0.8.0 — 2026-11-11

### Changed

- **The app is now Chora.** A new icon, and the Chora name everywhere you
  see it: Finder, the menu bar, Settings, the welcome screens and the
  permission prompts. Your settings, clipboard history and shelf carry
  over, and updates keep coming as before. An existing copy keeps its old
  file name until you rename it to Chora in Applications.
- **Updates install on their own.** New versions now download in the
  background and install when you quit, without asking first. Turn this
  off with Automatically download updates in Settings.

---

## 0.7.0 — 2026-10-15

### Added

- **A volume panel beside the player.** A slim master slider with a glass
  knob that turns to clear Liquid Glass as you drag it, and a slider for
  each open music, video, social or browser app, plus anything making
  sound. Turn an app down without touching the rest. An app is only
  processed while its slider is below 100%. macOS asks once to allow audio
  capture.
- **Edit events from the Calendar tab.** Drag an event to move it, or drag
  either end to resize, in 15 minute steps, saved to your calendar.
- **A details box for each event.** Click an event for its time, calendar,
  location, guests and notes, with Open in Calendar and Delete. Deleting a
  repeating event asks whether to remove this event, this and following,
  or all of them.
- **Google Tasks on the Calendar tab.** Tasks due on the day you're viewing
  show above the timeline and can be ticked off. Google Tasks don't sync to
  the Mac's calendar, so this signs in to Google directly with your own
  Cloud client; set it up in Settings › Calendar. Nothing changes until you
  sign in.

### Changed

- **Overlapping events stack top to bottom.** Events starting within an
  hour of each other get their own rows instead of being squeezed side by
  side, and event blocks are solid so the hour lines no longer cut through
  them.
- **The Calendar tab asks for calendar access each time it opens.** If
  access was denied, it points you to System Settings.
- **The small calendar beside the player is gone**, replaced by the volume
  panel. The full Calendar tab is unchanged.

### Fixed

- **The volume slider shows your real volume** after the output device
  changes (AirPods, a monitor), instead of a stale reading until you move it.

## 0.6.2 — 2026-10-14

### Changed

- **Updates are found within the hour.** The app checks for a new version
  at launch and then every hour, instead of about once a day, and no longer
  asks first whether to check automatically. Turn it off in Settings.
  Copies already on 0.6.1 or earlier keep the slower checks until they take
  this update.
- **Permissions stay granted across updates.** Builds are now signed with a
  stable identity, so macOS stops asking again for system audio, calendar
  and camera after every update. Each person is asked once more on this
  update, then not again.
- **Download and GitHub links point at this fork**, not the original
  project. The README drops the Homebrew command and the original's star
  chart, and lists Apple Silicon only.

---

## 0.6.1 — 2026-10-12

### Added

- **Calendar refreshes every 3 seconds while the notch is open.** It asks
  macOS to pull from Google and iCloud, then re-reads the day, and stops
  the moment the notch closes. macOS decides whether a pull is needed, so
  the timing isn't guaranteed.
- **Timer: an undo button.** After any reset, an undo arrow appears beside
  the stop button and puts back the time and running state you had. It
  goes away after 8 seconds, or when you start, stop, change the length or
  switch modes.

### Changed

- **Timer: tapping the selected length again starts it over.** Pick 25m
  while 25m is already selected and the countdown returns to the full
  length; a running timer restarts and keeps going. Before, it kept your
  progress.

---

## 0.6.0 — 2026-10-06

### Added

- **Calendar tab.** A fifth tab showing the day as one wide timeline:
  hours run left to right, events sit in lanes as blocks sized by their
  real start and end, all-day events are chips up top, and a red line
  marks now with earlier hours dimmed. Scroll the day sideways with two
  fingers or a mouse wheel, step between days with the arrows, click an
  event to open it, and use the expand button to give overlapping events
  more room.
- **Mirror: an expand button.** Hover the camera and press the corner
  button to enlarge it to a 420×236 preview across the whole row. The
  music player steps aside and the notch grows to fit; it resets when the
  mirror or the notch closes.
- **Option+1 to 5 switch tabs** while the notch is open: Home, Shelf,
  Clipboard, Timer, Calendar. The keys are only claimed while a notch is
  open, and need no extra permission.

### Changed

- **Tab icons sit a little closer together** so five fit beside the notch.

---

## 0.5.2 — 2026-10-05

### Fixed

- **Stopwatch time is never wiped by a timer length change.** The 0.5.1
  "new length starts fresh" fix applied to the stopwatch too.

---

## 0.5.1 — 2026-10-05

### Fixed

- **Changing a paused timer's length starts it fresh.** Time already used
  carried over, so switching a paused 45m to 50m resumed at 44:56 instead
  of 50:00. Picking the same length again still keeps your progress.
- **Changing the length after a timer finishes** clears the red finished
  state and shows the new full length.
- **Pressing play while typing a length** uses what you typed instead of
  quietly dropping it.

---

## 0.5.0 — 2026-10-02

### Added

- **Timer: lengths down to the second.** Click the custom chip to pick it;
  click it again to type a length like a microwave (`45` is 0:45, `230` is
  2:30; Return to set, Esc to cancel). The arrows step 5 seconds under a
  minute and a whole minute above it. Recent lengths keep their seconds.
- **Timer: recent lengths.** Every countdown you start is remembered —
  newest first, no repeats, presets left out, last four kept — as chips
  beside the presets.
- **Music and a timer together in the closed notch.** Album art and the
  visualizer on the left, the countdown on the right. Hover or click the
  left half to open music, the right half to open the timer.
- **Auto-updates from this fork.** Builds from this fork's releases now
  check this fork's own signed update feed instead of upstream's.

### Changed

- **Timer: the custom chip keeps its own number** when you pick a preset,
  and the arrows step from whatever is selected — 25m then up gives 26m.
- **Timer: every duration chip is the same size**, custom one included.

### Fixed

- **The timer ring moves smoothly and matches the time exactly.** It used
  to step once a second, and its rounded ends made 50% look like ~52%. The
  countdown also ends on the dot instead of up to a second late.
- **A finished timer no longer stays open on every monitor.** Once you
  hover it on one, the pop-ups on the others close.
- **Lyrics no longer load for the wrong song.** Results are matched by
  track length, so a remix or cover with the same title isn't picked.
- **The current lyric line stays centered.** Wrapped lines used to push it
  steadily toward the bottom of the panel.
- **Scrolling through lyrics underlines the line you're on**, like
  Spotify.
- **Spotify's progress bar no longer runs ~0.2s ahead** of the audio.

---

## 0.4.0 — 2026-09-15 23:41

### Added

- **Music: a synced lyrics panel**, toggled by a button next to the mirror.
  Shares that slot with the mirror and a new calendar toggle — picking one
  always clears the other two. Lines snap into place the instant playback
  crosses each timestamp, wrap instead of ever truncating with an ellipsis,
  and a wrapped line now gets a real gap before the next one. Scrub through
  it with two fingers (or a mouse wheel) independent of playback, click any
  line to seek there directly, and a "Sync" pill brings it back to live
  tracking.
- **Music: pause on mute, resume on unmute.** Opt-in in Settings > Media.
  Only resumes a pause it caused itself — a manual pause while muted is left
  alone.
- **Calendar: a toggle button**, on by default so the music player never
  ends up stretched alone with nothing beside it.

### Fixed

- **Mirror no longer gets stuck as the active slot after the notch closes.**
  Closing it tore the camera preview down without telling the view model,
  which left lyrics and calendar permanently locked out of the shared slot.
- **Mirror/lyrics/calendar buttons now work from any tab**, not just Home —
  they used to toggle state with nothing visible to show for it.
- **Calendar no longer polls in the background.** Refreshes on appear and on
  notch open/close instead; also fixes a startup race where fetching events
  before the calendar list finished loading silently returned nothing.

---

## 0.3.4 — 2026-09-12 17:05

### Added

- **Shelf: a Select All / Deselect All button**, top-right, tucked under the
  battery indicator like the clipboard tab's own corner buttons. Selects
  every item on the shelf (not just visible stack tiles) so it lines up with
  what a drag-out actually carries, and doubles as the way to clear a
  selection now that a background tap no longer does that.

---

## 0.3.3 — 2026-09-12 16:18

### Fixed

- **Dragging several selected shelf items out together now actually carries
  all of them.** Pressing down on a card that's already selected fired the
  sticky-multi-select toggle immediately, before the drag-distance check ever
  ran — so starting a drag from one of several selected cards dropped it from
  the selection first, and the drag fell back to just that single card. The
  click is now held until mouseUp, and only applied if no drag happened.

---

## 0.3.2 — 2026-09-12 15:02

### Fixed

- **Clipboard history now captures from launch, not from first opening the
  tab.** `ClipboardManager` is a lazy singleton whose `init()` is what starts
  the pasteboard poll loop; the only thing touching it was `ClipboardView`
  itself, so nothing was recorded until that tab was opened once — and even
  the copy made right before that first visit was missed, since `init()`
  seeds its baseline from whatever's already on the pasteboard at that
  moment. Now touched once at launch instead.

---

## 0.3.1 — 2026-09-12 13:47

### Fixed

- **"Remember last tab" actually remembers the last tab.** On close, a
  shelf-has-files check ran before this setting was ever consulted, so having
  anything on the shelf — which is most of the time, once you've used it once
  — forced a jump to Shelf regardless. The setting is off by default; turn it
  on in Settings → General.

---

## 0.3.0 — 2026-09-12 11:19

### Added

- **Shelf: pinning.** Right-click an item to pin it. Pinned items sort to the
  left of the row and keep their order among themselves, so the ones worth
  keeping stay reachable instead of being pushed off the end by newer drops.
  A pinned item also survives "remove from shelf after dragging".
- **Shelf: stacks.** Dropping several files at once now lands as a single tile
  with a count badge instead of one card per file. Click to expand it in place,
  click the marker to collapse. Dragging a collapsed stack drags the whole
  group.
- **Shelf: sticky multi-select.** A plain left click adds to the selection
  rather than replacing it, so several items can be highlighted at once and
  dragged or shared together. Clicking an item again deselects it.

### Changed

- **Shelf: removed the AirDrop / quick-share tile**, along with its now-unused
  Quick Share provider picker in Settings. The row gets that width back, and
  sharing stays available through right-click and drag-out.
- **Shelf: contents are clipped to the panel**, with the dashed border drawn
  over the top, so a card scrolling toward either end passes under the boundary
  instead of across it. Both ends fade out over 24pt.

### Fixed

- **Shelf: the horizontal scroll bar works.** It was driving an `NSScrollView`
  looked up through `enclosingScrollView`, which came back empty, so every drag
  silently did nothing. The row now owns its scroll offset directly.
- **Shelf: the bar is sized from item count** rather than a measurement, so it
  is correct on the first frame and scales as items are added.
- **Shelf: a left click keeps its highlight.** A clear-on-tap gesture covered
  the whole panel, cards included, and wiped the selection immediately after
  each click.

---

## 0.2.0 — 2026-09-11

### Added

- **Shelf: remove buttons.** Hovering a card shows an X in its top-right
  corner; the circle turns red under the cursor. Both the click and the hover
  are handled in AppKit, since SwiftUI's hit-testing stops at the drag view
  covering each card.
- **Shelf: hover highlight.** A light-blue border and faint fill, ranked below
  drop-target and selection so it never paints over them.
- **Shelf: wheel and trackpad scrolling** over the row, which previously
  changed notch tab instead.

### Changed

- **Timer tab laid out as a row** — readout on the left, presets and controls
  beside it — instead of a column. It no longer grows the notch to fit itself,
  so it matches the height of every other tab rather than hanging below as its
  own box.
- **Timer/Stopwatch mode buttons swapped**, Timer first.
- **Running timer's readout nudged 8pt** toward the screen edge.
- **Closed notch narrowed by 2pt**, one point off each edge.

### Fixed

- **Countdown no longer skips 4:59.** Ticks land just past each second
  boundary, so flooring took 5:00 straight to 4:58. Countdown display now
  rounds up; the stopwatch still floors, to stay consistent with the hundredths
  beside it.
- **Play on a finished countdown reruns it** instead of instantly re-firing
  completion.

---

## 0.1.0 — 2026-09-10

### Fixed

- **Closing the notch animates instead of teleporting.** The panel's height
  tracked the window rather than its own animated value: expanding grew the
  window up front so there was something to animate into, but collapsing held
  the window open until the end, so nothing moved until it snapped shut.
- **Collapse no longer flickers.** Four separate races — a superseded
  collapse's completion handler yanking the window down, a resting-height
  baseline overwritten mid-animation, a tab switch zeroing both heights by
  hand, and a deferred `setFrame` compositing stale bits for a frame.
- **A collapsing panel no longer reads as a mouse-exit** and closes the whole
  notch part way through.
