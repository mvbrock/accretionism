extends TestCase


func _count_of(fleet: Fleet, service: Fleet.Service) -> int:
	return fleet.transports.filter(func(t: Transport) -> bool: return fleet.service_of[t] == service).size()


func test_world_counts() -> void:
	var fleet := World.build()
	assert_true(fleet.cyclers.size() == 6, "six cyclers")
	assert_true(fleet.transports.size() == 30, "thirty transports")
	var split := {Fleet.Service.SHUTTLE: 10, Fleet.Service.TENDER: 14, Fleet.Service.EXPRESS: 6}
	for service in split:
		assert_true(_count_of(fleet, service) == split[service], "%d %s" % [split[service], Fleet.Service.find_key(service)])
	assert_near(fleet.day, Config.WARMUP_START, 1e-9, "starts at the warm-up day")


func test_services_start_parked_at_their_home() -> void:
	var fleet := World.build()
	var homes := {}
	for t in fleet.transports:
		assert_true(t.state == Transport.State.AT_BODY, "%s starts parked" % t.name)
		var key := "%s %s" % [Fleet.Service.find_key(fleet.service_of[t]), Orbits.body_name(t.body)]
		homes[key] = homes.get(key, 0) + 1
	var expected := {"SHUTTLE Earth": 5, "SHUTTLE Moon": 5, "TENDER Earth": 7, "TENDER Mars": 7,
		"EXPRESS Earth": 3, "EXPRESS Mars": 3}
	assert_true(homes == expected, "homes %s" % homes)


func test_world_applies_the_configured_timetable() -> void:
	World.build()
	assert_near(Cycler.cycle_days, Config.CYCLE_DAYS, 1e-9, "cycle length")
	assert_near(Cycler.short_leg_days, Config.SHORT_LEG_DAYS, 1e-9, "short leg")
