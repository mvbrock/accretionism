extends TestCase


## A sim at day 0 with every party mid-journey and no random events, so a test
## strikes the ship it wants.
func _quiet_sim() -> Sim:
	return Sim.new(true, false)


func _party_where(sim: Sim, condition: Callable) -> Party:
	for party in sim.parties:
		if condition.call(party):
			return party
	return null


func _is_on_cycler(party: Party) -> bool:
	return party.aboard == null and party.place is Cycler


func _entry_index(party: Party, text: String) -> int:
	return party.members[0].history.find_custom(func(entry: Dictionary) -> bool: return entry.text == text)


func _count_entries_starting(party: Party, prefix: String) -> int:
	return party.members[0].history.filter(func(entry: Dictionary) -> bool: return entry.text.begins_with(prefix)).size()


func _flyby_of(cycler: Cycler, trip: Trip) -> float:
	return cycler.leg_at(trip.depart_day).start_day


func _fill(trips: Array) -> void:
	for trip in trips:
		trip.booked = trip.seats


func test_life_support_transport_everyone_off() -> void:
	var sim := _quiet_sim()
	var party := _party_where(sim, func(p: Party) -> bool: return p.aboard != null and p.route.size() >= 2)
	var trip := party.aboard
	var later := party.route[1]
	var later_booked := later.booked
	var riders := sim.parties.filter(func(p: Party) -> bool: return p.aboard == trip)
	Malfunctions.strike(sim, trip.ship, Malfunctions.LIFE_SUPPORT_FAULT)
	var text := "Life-support fault on %s; getting off at %s" % [trip.ship.name, Fleet.target_name(trip.to)]
	for rider in riders:
		assert_true(rider.route.size() == 1 and rider.route[0] == trip, "party %d gets off at the next stop" % rider.id)
		assert_true(_entry_index(rider, text) != -1, "party %d's entry names the ship" % rider.id)
	assert_true(later.booked <= later_booked - party.size(), "the trips after the stop are given back")
	sim.advance_to(trip.arrive_day + 0.001)
	for rider in riders:
		assert_true(rider.aboard == null and is_same(rider.place, trip.to), "party %d is off" % rider.id)
	var replanned_at := _entry_index(party, "Re-planned from %s to %s" % [Fleet.target_name(trip.to), Fleet.target_name(party.destination)])
	assert_true(replanned_at != -1 and party.members[0].history[replanned_at].cause == "forced exit", "a party whose route went on re-plans from the stop")
	assert_true(not party.route.is_empty() and party.route[0].depart_day > trip.arrive_day, "and has a new route from there")


func test_life_support_skips_stabilizing_party() -> void:
	var sim := _quiet_sim()
	var party := _party_where(sim, func(p: Party) -> bool: return p.aboard != null)
	var trip := party.aboard
	Planner.cancel(party)
	party.state = Party.State.HELD
	party.stable_until = sim.day + 10.0
	var history_size := party.members[0].history.size()
	Malfunctions.strike(sim, trip.ship, Malfunctions.LIFE_SUPPORT_FAULT)
	assert_true(party.aboard == trip and party.route.is_empty() and party.state == Party.State.HELD, "a patient that can't be moved stays put")
	assert_true(party.members[0].history.size() == history_size, "and nothing is written")


func test_forced_exit_at_destination_arrives() -> void:
	var sim := _quiet_sim()
	var party := _party_where(sim, func(p: Party) -> bool:
		return p.aboard != null and p.route.size() == 1 and is_same(p.destination, p.aboard.to) and not p.aboard.to is Cycler)
	var trip := party.aboard
	Malfunctions.strike(sim, trip.ship, Malfunctions.LIFE_SUPPORT_FAULT)
	sim.advance_to(trip.arrive_day + 0.001)
	assert_true(party.state == Party.State.ARRIVED, "a party whose stop is its destination arrives")
	assert_true(_count_entries_starting(party, "Re-planned") == 0, "and does not re-plan")


func test_life_support_cycler_plans_trip_off() -> void:
	var sim := _quiet_sim()
	var party := _party_where(sim, func(p: Party) -> bool: return _is_on_cycler(p) and not p.route.is_empty())
	var cycler: Cycler = party.place
	var other := _party_where(sim, func(p: Party) -> bool: return _is_on_cycler(p) and p.place != cycler and not p.route.is_empty())
	var other_route := other.route.duplicate()
	Malfunctions.strike(sim, cycler, Malfunctions.LIFE_SUPPORT_FAULT)
	var group := _next_exit_group(sim, cycler)
	assert_true(not party.route.is_empty() and group.has(party.route[0]), "the party plans the next trip off the cycler")
	assert_true(party.state == Party.State.TRAVELLING and party.route[0].from == cycler, "and is travelling")
	assert_true(_count_entries_starting(party, "Life-support fault on %s; leaving via " % cycler.name) == 1, "the entry names the cycler and the body")
	assert_true(other.route == other_route, "a party on another cycler is not affected")


func _occupied_cyclers(sim: Sim) -> Array[Cycler]:
	var cyclers: Array[Cycler] = []
	for party in sim.parties:
		if _is_on_cycler(party) and not cyclers.has(party.place):
			cyclers.append(party.place)
	return cyclers


func _next_exit_group(sim: Sim, cycler: Cycler) -> Array:
	var groups := Malfunctions.exit_groups(sim, cycler)
	return [] if groups.is_empty() else groups[0]


func _would_ride_past(sim: Sim, riders: Array) -> Array:
	return riders.filter(func(p: Party) -> bool:
		var plain := Planner.plan(sim.schedule, p.place, sim.day, p.destination, p.size())
		return plain.is_empty() or not _next_exit_group(sim, p.place).has(plain[0]))


func _assert_leaving_at_next_open_flyby(sim: Sim, riders: Array) -> void:
	for party in riders:
		var cycler: Cycler = party.place
		assert_true(party.must_leave == cycler, "party %d is still ordered off %s" % [party.id, cycler.name])
		assert_true(not party.route.is_empty() and _next_exit_group(sim, cycler).has(party.route[0]),
				"party %d leaves at the next open flyby" % party.id)


func test_exit_order_survives_change_of_mind() -> void:
	var sim := _quiet_sim()
	var riders := sim.parties.filter(_is_on_cycler)
	for cycler in _occupied_cyclers(sim):
		Malfunctions.strike(sim, cycler, Malfunctions.LIFE_SUPPORT_FAULT)
	# Some new destinations are reached sooner by riding on than by leaving at the next flyby.
	var changed: Array = []
	for party in riders:
		for attempt in 40:
			Incidents.change_mind(sim, party)
			if not _would_ride_past(sim, [party]).is_empty():
				changed.append(party)
				break
	assert_true(not changed.is_empty(), "a plain plan to the new destination would keep someone aboard past the next open flyby")
	_assert_leaving_at_next_open_flyby(sim, changed)


func test_exit_order_cleared_once_off() -> void:
	var sim := _quiet_sim()
	var party := _party_where(sim, _is_on_cycler)
	var cycler: Cycler = party.place
	Malfunctions.strike(sim, cycler, Malfunctions.LIFE_SUPPORT_FAULT)
	var tender := party.route[0]
	sim.advance_to(tender.depart_day + 0.001)
	assert_true(party.aboard == tender and party.must_leave == null, "boarding a tender off the cycler ends the order")


func test_tenders_full_stays_aboard() -> void:
	var sim := _quiet_sim()
	var party := _party_where(sim, func(p: Party) -> bool: return _is_on_cycler(p))
	var cycler: Cycler = party.place
	var groups := Malfunctions.exit_groups(sim, cycler)
	assert_true(groups.size() >= 3, "the schedule has three flybys of the cycler to test with")
	_fill(_next_exit_group(sim, cycler))
	var first_flyby := _flyby_of(cycler, groups[0][0])
	var second_flyby := _flyby_of(cycler, groups[1][0])
	var third_flyby := _flyby_of(cycler, groups[2][0])
	Malfunctions.strike(sim, cycler, Malfunctions.LIFE_SUPPORT_FAULT)
	var full_at_first := "Tenders full at %s; staying aboard %s" % [Fleet.target_name(cycler.leg_at(first_flyby + 1.0).from), cycler.name]
	assert_true(party.state == Party.State.HELD and party.route.is_empty() and party.aboard == null, "with no room it stays aboard, with no route")
	assert_true(_entry_index(party, full_at_first) != -1, "the entry says the tenders are full")
	assert_near(party.exit_retry_at, second_flyby, 1e-6, "it tries again at the next flyby")
	sim.advance_to(second_flyby - 0.01)
	assert_true(_count_entries_starting(party, "Tenders full") == 1, "the entry is written once while waiting for the flyby")
	assert_true(party.state == Party.State.HELD and party.route.is_empty(), "and it stays aboard")
	_fill(_next_exit_group(sim, cycler))
	sim.advance_to(second_flyby + 0.01)
	assert_true(_count_entries_starting(party, "Tenders full") == 2, "the next flyby has no room either, and says so")
	assert_near(party.exit_retry_at, third_flyby, 1e-6, "it tries again at the flyby after")
	sim.advance_to(third_flyby + 0.01)
	assert_true(party.state == Party.State.TRAVELLING and not party.route.is_empty(), "the third has room and it leaves")
	assert_near(_flyby_of(cycler, party.route[0]), third_flyby, 1e-6, "by one of that flyby's tenders")
	assert_true(_count_entries_starting(party, "Tenders full") == 2, "with no more full entries")
	assert_true(_count_entries_starting(party, "Life-support fault on %s; leaving via " % cycler.name) == 1, "and one entry for leaving")


func test_daily_roll_strikes_ships() -> void:
	var sim := Sim.new()
	var life_support := 0
	for party in sim.parties:
		life_support += _count_entries_starting(party, "Life-support fault on")
	assert_true(life_support > 0, "the daily roll causes life-support faults")


func test_ship_course_unchanged() -> void:
	var struck := _quiet_sim()
	var control := _quiet_sim()
	for ship in struck.fleet.ships():
		Malfunctions.strike(struck, ship, Malfunctions.LIFE_SUPPORT_FAULT)
	for sim in [struck, control]:
		sim.advance_to(60.0)
	for cycler in struck.fleet.cyclers:
		var control_cycler := control.fleet.cyclers[struck.fleet.cyclers.find(cycler)]
		assert_true(cycler.position(60.0) == control_cycler.position(60.0), "%s keeps its timetable" % cycler.name)
	for i in struck.fleet.transports.size():
		var ship := struck.fleet.transports[i]
		var control_ship := control.fleet.transports[i]
		assert_true(ship.state == control_ship.state and ship.target == control_ship.target, "%s keeps its trips" % ship.name)
		assert_true(struck.fleet.position_of(ship, 60.0) == control.fleet.position_of(control_ship, 60.0), "%s is where it would be" % ship.name)
