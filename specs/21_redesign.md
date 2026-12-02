# Spec 21: tab bar redesign and light mode (approved 2026-12-02)

Ports the approved HTML redesign (Daily Agent previews, 2026-12-02) into the app. It changes rules in spec 10, so those changes are proposed below as a diff, not applied to spec 10 yet.

## What changed
* Navigation: a bottom glass tab bar (today, calendar, agent, money) and a round quick add button next to it, which opens the add item sheet for today. The drawer and menu button are gone. Settings opens from a gear on Today.
* Today: the weekday title with the check in streak under it, and the sunrise (check in), light mode and settings buttons on the right. The why, mantra, vision, obstacle plan and identity blocks moved into the morning check in (spec 20). Order: check in card, yesterday line, deadlines (the first one as the hero card, "at risk" in orange), explanation, plan, today's goal, reps, stretch card, schedule, mailbox, end of day, footer.
* Streak: days in a row with a morning check in, kept on the phone. 3 days turns orange, 7 gets a flame and a tint, 14 a solid orange chip, 30 a gradient and "best yet". A missed day resets it.
* Calendar: the title is the month. The month and day subtitle is gone.
* Agent: "Agent" title with the chats button beside it. The suggestion chips on the empty state are gone.
* Money goals: a half ring gauge of what's left to spend this month, budget rows with "$X left" or "$X over" (orange), then the stretch card, then savings goals with an on track or behind tag and "$X a month to hit it by" the due date.
* Light mode: a toggle on Today, remembered on the phone. Every gray mirrors in light mode. The check in, homework session and splash stay dark.

## Proposed diff to spec 10
* Look and feel: "dark only, with no accent colors" becomes "dark by default with a light mode toggle, and one deep orange accent for what is at risk, over, or behind". "No subtitles under titles" stays.
* Navigation rule 1 and 2: replace the drawer and the menu button with the bottom tab bar and quick add button above. Digest stays reachable from the agent ("daily full").
* AC10.7, AC10.8 and AC10.25: replace the drawer criteria with "the tab bar switches between today, calendar, agent and money, the current tab is highlighted, and the app opens on today".

## Acceptance criteria
* AC21.1 The tab bar switches screens and highlights the current one. Quick add opens the add item sheet for today.
* AC21.2 The gear on Today opens settings. An unconfigured app still opens on settings.
* AC21.3 The streak counts days in a row, stays through yesterday, and resets after a missed day (Checks/main.swift).
* AC21.4 Monthly need and on track math (Checks/main.swift).
* AC21.5 The light mode toggle flips every screen except the check in, homework session and splash.

## Pass 2: one to one with the preview
* Geist is bundled in the app (Sources/Fonts, OFL license), and every color uses the preview's tokens for dark and light.
* Today: a week strip of rings (share of input goals hit), the first deadline as a hero card with a start block timer and snooze, a read only plan card, reps and "moving the needle" side by side. Removed from Today: today's goal, the explanation, deadlines 2 and 3, the schedule, the mailbox (now behind "moving the needle"), the stretch card.
* Calendar: a month heatmap (shade is how busy, outline is something due) and a day timeline. The app now loads every day of the month.
* Agent: ask and homework segmented control, a glass composer, homework shows what's coming up from iCollege.
* Money: three tabs, overview, activity, goals. The banks tab is now "manage" in activity. Removed: the range toggle, the spend calendar, the season switch. Overview has the 30 day spend chart against the 30 days before, coming up bills with brand marks, and where it went.

## Not done
* Not yet run on a phone: no Xcode on this Mac, only the mac typecheck.

## Status
* The spec 10 diff above was approved by John on 2026-12-02 and applied to spec 10.
