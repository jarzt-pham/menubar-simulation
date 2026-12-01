# MenuLife

A tiny, cozy life simulation that lives entirely inside the macOS menu bar. Your little character works from home, studies for a better job, buys a car, goes fishing, eats and sleeps, while the sky follows a full day/night cycle.

![A day in town: sleeping, walking to school, studying, working from home, fishing at dusk, driving out of town at night](docs/preview.png)

Native Swift + AppKit + Core Graphics in a single file, with no dependencies. There are no windows or popovers: everything is drawn inside the status item.

## Playing

The menu bar strip has three parts:

```
[ $1234  ⚡━━━  ♥━━ ] [ the town, live ] [ 💼 🎓 🚗 🐟 🍔 🌙 ]
     money, energy,      follows the         where to go
     happiness           character           next
```

The buttons pick **where the character should go**, not which scene to show. The character walks there through town, goes in through the door, and only then starts the activity.

- **Click a destination** to send the character there. Click it again to send them home.
- **Click the scene** to see the time and what the character is doing.
- **Right-click** (or Ctrl+click) for full stats, Start Over and Quit.
- Hover over anything for a tooltip.

### The town

One street runs through town, and the view follows the character along it:

```
  ~~~ lake ~~~ dock | 🌳 home 🚗 | diner | school | office tower | → road out of town
```

The home, diner, school and office have insides: going through a door fades into the room, and the character walks between the door and the bed, table or desk. Driving means walking to the car, driving down the street and out of town onto the highway. Stopping drives the car back home and parks it.

### A day in town

| Destination | Effect per in-game hour once there |
| --- | --- |
| 💼 Work | **From home** at the desk next to the bed: +$8. After graduating, **at the office**: +$20. Pay drops to 50% when unhappy. Energy −6, happiness −4. An 8-hour shift, then home. |
| 🎓 Study (school) | $2 tuition, energy −5, happiness −3. After 24 hours of school you graduate and 💼 takes you to the office. The chalkboard keeps a tally of your hours. |
| 🚗 Drive (highway) | Buy a car for $300 first. Happiness +10, energy −3, $4 for gas. Drives home when the money runs out. |
| 🐟 Fish (dock) | Happiness +6, energy −3. Fish are caught by playing the fishing minigame (see below). |
| 🍔 Eat (diner) | $10, paid at the table. Energy +30, happiness +8 over one hour, then walks home. |
| 🌙 Sleep (bed) | Energy +12.5. The alarm rings at 6:00, but with low energy they sleep in until rested. |
| 🏠 Home (yard) | Idle: energy −1, happiness −1. At 23:00 they go to bed on their own. |

Walking costs a little energy (−1.5 per hour). If energy drops very low, the character heads home to bed by themselves.

### Fishing

At the end of the dock the view switches to a close-up of the pond, with the bobber in the middle:

1. **Wait for a bite.** The bobber bobs gently for 3–10 seconds. Clicking now is too early, and the wait starts over.
2. **Strike.** The bobber is pulled under and shakes. Click within about a second to hook the fish (a "!" pops up). Too slow, and it spits out the bait.
3. **Reel it in.** A bar appears with the fish swimming back and forth. Hold the mouse to push the green catch zone right; release it and the zone drifts back left. While the fish is inside the zone, the green line on top fills up; a full line (5 seconds) lands the fish. When the fish slips out, the green line drains and the red escape meter below fills up instead. If the red meter fills, the fish gets away.

| Fish | Price | Notes |
| --- | --- | --- |
| Minnow | $4 | Common, slow |
| Perch | $8 | Common |
| Carp | $12 | Slow but steady |
| Bass | $14 | Quick |
| Catfish | $20 | Only bites at night (20:00–5:00) |
| Golden Koi | $60 | Rare, fast, small catch zone |

Every catch is sold right away. The first of each species also pays a $20 bonus and goes into the **fish book** (right-click → Fish Book), and one of each species you've collected swims in the **aquarium** above your bed. Fish are only caught while you play, so fishing while away just keeps the character happy.

### Time and idle play

- **1 real minute = 1 in-game hour**, so a full day takes 24 minutes. The sky, sun, moon, stars and lit windows follow the in-game clock.
- **The game keeps going while you're away**, walking around included. When you come back it catches up on up to one in-game day (24 real minutes), and shows how much money you made.
- Progress is saved automatically, and saves from older versions keep their progress.

### Battery

- **Low frame rate:** 12 fps, 8 fps while sleeping, and 30 fps only while the character is walking or driving.
- **Coalesced timer:** the timer has a tolerance, so macOS can group its wake-ups with other work.
- **Small redraws:** each frame redraws only the scene; the HUD and buttons redraw when their values change.
- **Measured:** about 1.5–2% of one CPU core while visible (Apple Silicon), and 0% when hidden.
- **Paused when hidden:** animation stops completely when the menu bar is hidden (full-screen apps, menu bar managers) or the display sleeps. The simulation catches up from the real clock afterwards.

## Install

Requires macOS 12 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/jarzt-pham/menubar-simulation.git
cd menubar-simulation
./build.sh
open MenuLife.app
```

To keep it around, copy it to Applications and add it under **System Settings → General → Login Items**:

```bash
cp -R MenuLife.app /Applications/
```

**Can't see it?** Menu bar managers such as Ice, Bartender or Hidden Bar may hide new items, so drag **MenuLife** into the visible section. On a MacBook with a notch, a crowded menu bar can also hide it. The game is about 310pt wide.

## Roadmap

This MVP keeps the core loop small on purpose. Ideas toward a bigger, GTA-like open world:

- A small city map you drive through, with districts (downtown, beach, suburbs) instead of separate scenes.
- Jobs and missions: deliveries, taxi rides, races, with payouts and timers.
- More things to own: apartments, better cars, garages.
- NPCs walking and driving around, traffic and police.
- Shops, upgrades and skills (fishing, driving, career level).
