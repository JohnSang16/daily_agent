# 20 Morning check in (iOS)

## Purpose
The first thing each morning: the agent talks me into the day in about two minutes, so the why, the plan and the obstacle are said out loud before anything else, instead of being five blocks to scroll past on the dashboard.

## Behavior
1. After the launch splash, once per day, a full screen panel opens over a blurred app. A sunrise button next to the dashboard title opens it again any time. It turns orange once today's check in is done.
2. The steps, in order: a greeting ("good morning, John"), how I'm walking in (rested, okay, running on empty), the why (said out loud), one breath (in through the nose 4s, hold 4s, out through the mouth 6s, a capsule that fills and drains), identity, the vision with a swipeable photo board, the most likely obstacle (my phone, feeling tired, overthinking it), the plan for it, the mantra, then "stare at a wall for 10 minutes" before deep work.
3. Feeling tired shows the lock in doc's reset list as picks (shower, push ups, jump, cold water, protein bar, caffeine, short nap). Overthinking shows the fear line: discomfort or danger, and 99% of the time it's discomfort.
4. Lines the agent says fade in quickly. Lines I say out loud fade in slowly, one word at a time. Reduce Motion shows them at once.
5. Back, next and the step dots move between steps. "skip for now" closes it without saving.
6. Identity, vision and mantra come from `/digest`. A step is left out if its field is missing. The why is fixed text in the app.
7. Finishing saves the picked obstacle and its if/then plan through the existing check in endpoint. Nothing else is sent anywhere.
8. Vision board photos are picked from the photo library, shrunk, and stored only in the app's own folder with file protection. They are never uploaded and never committed to the repo.

## Deviations from spec 10 (proposed)
Spec 10 says no accent colors, no cards, and nothing animates unless tapped. This screen uses one deep orange accent (for "running on empty" and the done state of the sunrise button), choice cards, and the breath animation. Proposed change to spec 10 "Look and feel": allow one deep orange accent for at risk or done states, and allow motion inside the morning check in.

## Acceptance criteria
* AC20.1 On the first launch of a day, the check in opens after the splash. A second launch the same day goes straight to the dashboard.
* AC20.2 The sunrise button opens it at any time.
* AC20.3 Back, next and the dots jump between steps, and skip closes it with nothing saved.
* AC20.4 Finishing after picking an obstacle saves `obstacle` and `if_then` for today. Finishing without picking one saves nothing.
* AC20.5 Photos added to the board appear on the next open and are not sent over the network.
* AC20.6 With Reduce Motion on, lines appear whole and the breath still counts down.

## Open questions
1. Should "running on empty" also trim today's plan to just the #1 task?
2. Should the check in count toward the streak?
