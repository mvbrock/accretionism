class_name Malfunctions
extends RefCounted
## The daily roll for life-support faults, and what a fault does to the parties
## it strikes. A malfunction never changes a ship's course, only
## its passengers' plans.

const LIFE_SUPPORT_FAULT := "life-support fault"
const CAUSE := "ship malfunction"


static func install(sim: Sim) -> void:
	sim.on_daily.append(_roll_ships)


static func strike(sim: Sim, ship: Variant, kind: String) -> void:
	match kind:
		LIFE_SUPPORT_FAULT:
			if ship is Cycler:
				_fault_cycler_life_support(sim, ship)
			else:
				_fault_transport_life_support(sim, ship)
		_:
			push_error("Nothing handles the %s malfunction" % kind)


static func exit_groups(sim: Sim, cycler: Cycler) -> Array[Array]:
	var groups: Array[Array] = []
	var group_of_flyby := {}
	for trip in sim.schedule.departing_after(sim.day):
		if not is_same(trip.from, cycler):
			continue
		var flyby: float = cycler.leg_at(trip.depart_day).start_day
		if not group_of_flyby.has(flyby):
			group_of_flyby[flyby] = []
			groups.append(group_of_flyby[flyby])
		group_of_flyby[flyby].append(trip)
	return groups


static func resume_exit(sim: Sim, party: Party) -> void:
	var is_waiting := party.state == Party.State.HELD and party.route.is_empty() and party.aboard == null \
			and party.place is Cycler and not party.is_on_medical_route(sim.day)
	if is_waiting:
		_leave_cycler(sim, party, party.place)


static func _roll_ships(sim: Sim, _day: int) -> void:
	for ship in sim.fleet.ships():
		if sim.rng.randf() < Config.LIFE_SUPPORT_CHANCE:
			strike(sim, ship, LIFE_SUPPORT_FAULT)


static func _fault_transport_life_support(sim: Sim, ship: Transport) -> void:
	var trip := sim.trip_in_flight(ship)
	if trip == null:
		return
	for party in sim.parties:
		if party.aboard == trip and party.stable_until < sim.day:
			Planner.cancel(party)
			party.route = [trip] as Array[Trip]
			party.state = Party.State.TRAVELLING
			party.write(sim.day, "Life-support fault on %s; getting off at %s" % [ship.name, Fleet.target_name(trip.to)], CAUSE)


static func _fault_cycler_life_support(sim: Sim, cycler: Cycler) -> void:
	for party in sim.parties:
		if party.aboard == null and is_same(party.place, cycler) and party.stable_until < sim.day:
			_leave_cycler(sim, party, cycler)


## When the next flyby has no room, the party stays aboard and tries again at the flyby after.
static func _leave_cycler(sim: Sim, party: Party, cycler: Cycler) -> void:
	party.must_leave = cycler
	Planner.cancel(party)
	var groups := exit_groups(sim, cycler)
	if groups.is_empty():
		sim.replan(party, party.destination, sim.day, CAUSE)
		return
	var next_group := groups[0]
	if not next_group.any(func(trip: Trip) -> bool: return trip.seats_left() >= party.size()):
		_stay_aboard(sim, party, cycler, groups)
		return
	var via: Variant = Planner.soonest_body(sim.schedule, cycler, sim.day, party.size(), null, Orbits.Body.values())
	if via != null:
		party.write(sim.day, "Life-support fault on %s; leaving via %s" % [cycler.name, Fleet.target_name(via)], CAUSE)
	sim.replan(party, party.destination, sim.day, CAUSE, via)


static func _stay_aboard(sim: Sim, party: Party, cycler: Cycler, groups: Array[Array]) -> void:
	var flyby_planet: Orbits.Body = cycler.leg_at(groups[0][0].depart_day).from
	party.state = Party.State.HELD
	party.write(sim.day, "Tenders full at %s; staying aboard %s" % [Fleet.target_name(flyby_planet), cycler.name], CAUSE)
	if groups.size() > 1:
		party.exit_retry_at = cycler.leg_at(groups[1][0].depart_day).start_day
	else:
		party.exit_retry_at = groups[0].back().depart_day
