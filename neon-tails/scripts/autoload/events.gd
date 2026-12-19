extends Node
## Game-wide signals. Systems talk through these instead of holding references to each other.

## The wanted level changed (0 to 5 stars).
signal wanted_changed(stars: int)
## A line of story dialogue should be shown. `who` is the speaker's display name.
signal dialogue_line(who: String, text: String, seconds: float)
## The current objective text changed (empty string hides it).
signal objective_changed(text: String)
## A world-space marker for the current objective (Vector3.INF hides it).
signal objective_marker(position: Vector3)
## The player reached a named place (story triggers listen for this).
signal place_reached(place_id: String)
## A mission started, finished or failed.
signal mission_started(mission_id: String)
signal mission_completed(mission_id: String)
signal mission_failed(mission_id: String, reason: String)
## The weather changed: 0 dry, 1 full monsoon downpour.
signal rain_changed(amount: float)
## Lumo's hacking charge changed (0 to 1).
signal lumo_energy(amount: float)
## A short on-screen note, e.g. what a hack did ("Drone blinded").
signal toast(text: String)
## The clock moved: hour of day (0-24) and how dark it is (0 day, 1 night).
signal time_changed(hour: float, night: float)
## A one-off sound cue by name ("hack", "blip", "chime"); the sound system plays it.
signal sound(cue: String)
