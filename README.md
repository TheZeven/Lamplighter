# Lamplighter

Einherjar helper for the party leader: makes Glowing Lamp copies and hands them to party members who trade you.

> **Untested in game.** This has only been tested outside of the game, in a simulation with stubbed Windower functions and fake packets. It has never been run against the real server. Debug logging is on by default so the first real runs show each trade step in chat.

Load with `//lua l lamplighter`.

## Commands
| Command | What it does |
|---|---|
| `//lamp make` | Uses your Glowing Lamp until you hold one for yourself plus one for each party member who hasn't been given one. |
| `//lamp make 4` | Makes exactly 4 copies. |
| `//lamp auto` | Turns auto-answering trades on or off (on by default). |
| `//lamp status` | Lamps held, spares, free slots, the reservation's chamber, who has a lamp and who still needs one. |
| `//lamp reset` | Clears the list of who has been given a lamp. |
| `//lamp debug` | Turns step-by-step trade logging on or off (on by default for now). |

## How trades work
When a party member opens a trade with you in Hazhalm Testing Grounds, Lamplighter accepts, puts one Glowing Lamp in the window, and confirms. They just press OK.

- It never gives away your last lamp. If you have no spare, it makes one first.
- It only answers your own party, and only while your lamp is active.
- If the other player puts anything in their side of the window, it stops and leaves the trade to you.
- A trade that isn't finished within 30 seconds is cancelled.
- The list of who has a lamp resets when you start a new reservation.

Reserving the chamber and entering are not handled. Hand out all lamps before you enter: you must go in first, and nobody can trade with you once you're inside.
