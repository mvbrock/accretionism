class_name Incidents
extends RefCounted
## The daily rolls for a change of mind and for medical emergencies, and what an
## emergency does to its party. The hospital stay itself runs in Sim.

enum Severity { SERIOUS, CRITICAL }

const _CAUSE := "medical emergency"
const HOSPITAL_BODIES: Array[Orbits.Body] = [Orbits.Body.EARTH, Orbits.Body.MOON, Orbits.Body.MARS]


static func install(sim: Sim) -> void:
	sim.on_daily.append(_roll_change_of_mind)
	sim.on_daily.append(_roll_emergencies)


static func in_sentence(condition: String) -> String:
	if condition == condition.to_upper():
		return condition
	return condition.substr(0, 1).to_lower() + condition.substr(1)


static func change_mind(sim: Sim, party: Party) -> void:
	var options: Array = Orbits.Body.values().filter(func(body: Orbits.Body) -> bool:
		return body != party.destination and not (_is_at_body(party) and is_same(body, party.place)))
	var to: Orbits.Body = options[sim.rng.randi_range(0, options.size() - 1)]
	party.write(sim.day, "Changed plans: heading to %s instead" % Fleet.target_name(to), "change of mind")
	sim.replan(party, to, sim.day, "change of mind")


static func roll_severity(rng: RandomNumberGenerator, patient: Passenger) -> Severity:
	var critical_chance := Config.CRITICAL_BASE + _years_at_risk(patient) * Config.CRITICAL_PER_YEAR
	return Severity.CRITICAL if rng.randf() < critical_chance else Severity.SERIOUS


static func start_emergency(sim: Sim, party: Party, patient: Passenger, condition: String, severity: Severity) -> void:
	party.medical_return = party.destination
	party.patient = patient
	party.patient_condition = condition
	if severity == Severity.CRITICAL and not _is_at_body(party):
		_stabilize(sim, party)
	else:
		send_to_hospital(sim, party)


static func send_to_hospital(sim: Sim, party: Party) -> void:
	var hospital: Orbits.Body
	if _is_at_body(party):
		hospital = party.place
	else:
		hospital = _nearest_hospital(sim, party)
	if _is_on_cycler(party):
		_write_stabilized(sim, party, "stabilized in the infirmary, leaving by the next tender with room")
	else:
		_write_rerouted(sim, party, Fleet.target_name(hospital))
	if _is_at_body(party):
		sim.begin_hospital_stay(party)
	else:
		sim.replan(party, hospital, sim.day, _CAUSE)


static func _roll_change_of_mind(sim: Sim, _day: int) -> void:
	for party in sim.parties:
		if _rolls_events(sim, party) and sim.rng.randf() < _change_of_mind_chance(party):
			change_mind(sim, party)


static func _roll_emergencies(sim: Sim, _day: int) -> void:
	for party in sim.parties:
		if _rolls_events(sim, party):
			_roll_party_emergency(sim, party)


static func _roll_party_emergency(sim: Sim, party: Party) -> void:
	for member in party.members:
		for condition in member.conditions:
			var chance: float = condition.chance * (1.0 + _years_at_risk(member) * Config.AGE_RISK_PER_YEAR)
			if sim.rng.randf() < chance:
				start_emergency(sim, party, member, condition.name, roll_severity(sim.rng, member))
				return


static func _rolls_events(sim: Sim, party: Party) -> bool:
	return party.state != Party.State.ARRIVED and party.journey_start <= sim.day and not party.is_on_medical_route(sim.day)


static func _change_of_mind_chance(party: Party) -> float:
	var chance := 0.0
	for member in party.members:
		chance = maxf(chance, Config.CHANGE_OF_MIND[Passenger.Reason.keys()[member.reason]])
	return chance


static func _years_at_risk(passenger: Passenger) -> int:
	return maxi(0, passenger.age - Config.AGE_RISK_START_YEAR)


## A critical patient can't be moved, so the party is held until the stable period ends.
## Aboard a transport it keeps its trip, and the period starts when it gets off.
static func _stabilize(sim: Sim, party: Party) -> void:
	Planner.cancel(party)
	party.state = Party.State.HELD
	var held_from := sim.day
	var outcome := "stabilized in the infirmary"
	if party.aboard != null:
		party.route = [party.aboard] as Array[Trip]
		held_from = party.aboard.arrive_day
		outcome = "stabilized aboard %s, getting off at %s" % [party.aboard.ship.name, Fleet.target_name(party.aboard.to)]
	party.stable_until = held_from + sim.rng.randi_range(Config.STABLE_DAYS[0], Config.STABLE_DAYS[1])
	_write_stabilized(sim, party, outcome)


static func _write_stabilized(sim: Sim, party: Party, outcome: String) -> void:
	for member in party.members:
		if member == party.patient:
			member.add_history(sim.day, "%s emergency; %s" % [party.patient_condition, outcome], _CAUSE)
		else:
			member.add_history(sim.day, "%s's %s emergency; %s" % [
				party.patient.full_name, in_sentence(party.patient_condition), outcome], _CAUSE)


static func _write_rerouted(sim: Sim, party: Party, body: String) -> void:
	for member in party.members:
		if member == party.patient:
			member.add_history(sim.day, "%s emergency; re-routed to %s for treatment" % [party.patient_condition, body], _CAUSE)
		else:
			member.add_history(sim.day, "Re-routed to %s: %s's %s emergency" % [
				body, party.patient.full_name, in_sentence(party.patient_condition)], _CAUSE)


## The body of Earth, the Moon and Mars the party reaches soonest. With no route
## to any of them it picks the first, so the party waits for a route to open.
static func _nearest_hospital(sim: Sim, party: Party) -> Orbits.Body:
	var nearest: Variant = Planner.soonest_body(sim.schedule, party.place, sim.day, party.size(), party.aboard, HOSPITAL_BODIES)
	return HOSPITAL_BODIES[0] if nearest == null else nearest


static func _is_at_body(party: Party) -> bool:
	return party.aboard == null and not party.place is Cycler


static func _is_on_cycler(party: Party) -> bool:
	return party.aboard == null and party.place is Cycler
