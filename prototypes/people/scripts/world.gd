class_name World
extends RefCounted


static func build() -> Fleet:
	apply_settings()
	var fleet := Fleet.new()
	fleet.day = Config.WARMUP_START
	for entry in Config.CYCLERS:
		fleet.cyclers.append(Cycler.new(entry.name, Cycler.Direction[entry.direction], entry.phase_day))
	for entry in Config.TRANSPORTS:
		var transport := _transport_at(entry.name, entry.home)
		fleet.transports.append(transport)
		fleet.service_of[transport] = Fleet.Service[entry.service.to_upper()]
	return fleet


static func apply_settings() -> void:
	var angles := {}
	for body in Orbits.Body.values():
		angles[body] = Config.EPOCH_ANGLES_DEG[Orbits.body_name(body)]
	Orbits.configure(angles)
	Cycler.cycle_days = Config.CYCLE_DAYS
	Cycler.short_leg_days = Config.SHORT_LEG_DAYS


static func _transport_at(transport_name: String, home: String) -> Transport:
	for body in Orbits.Body.values():
		if Orbits.body_name(body) == home:
			return Transport.parked_at(transport_name, body)
	assert(false, "home '%s' matches no body" % home)
	return null
