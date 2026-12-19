class_name Lumo
extends Node
## Lumo, the runaway AI riding in Tim Tim's collar, can reach into the city's machines. Press hack (T):
## the nearest hackable thing within reach (a drone, a patrol car) is hit; with none in reach, Lumo blacks
## out the street lights around you, which also halves how far the drones can see there. Each hack uses
## charge, which refills over time.

const REACH := 40.0
const COST := 0.35
const REFILL := 0.06 # per second
const BLACKOUT_RADIUS := 40.0
const BLACKOUT_SECONDS := 20.0

var charge := 1.0
var life: StreetLife


func _process(dt: float) -> void:
	var before := charge
	charge = minf(1.0, charge + REFILL * dt)
	if not is_equal_approx(before, charge):
		Events.lumo_energy.emit(charge)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("hack"):
		hack()


func hack() -> void:
	var me := Heat.target()
	if not me:
		return
	if charge < COST:
		Events.toast.emit("Lumo needs to recharge")
		return
	var best: Node3D = null
	var best_d := REACH
	for n in get_tree().get_nodes_in_group("hackable"):
		var d := (n as Node3D).global_position.distance_to(me.global_position)
		if d < best_d:
			best_d = d
			best = n
	charge -= COST
	Events.lumo_energy.emit(charge)
	Events.sound.emit("hack")
	if best:
		Events.toast.emit(best.hack())
		return
	var off := life.blackout(me.global_position, BLACKOUT_RADIUS, BLACKOUT_SECONDS) if life else 0
	Heat.add_dark_zone(me.global_position, BLACKOUT_RADIUS, BLACKOUT_SECONDS)
	Events.toast.emit("Blackout: %d lights off for %d seconds" % [off, BLACKOUT_SECONDS])
