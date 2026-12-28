extends RefCounted
## TimePolicy: контрактная сигнатура evaluate(...) и все ветки политики.

const FakeClock = preload("res://tests/unit/fake_clock.gd")
const MIN := 60_000
const START := 1_700_000_000_000
const PLANNED := 25 * MIN
const DEADLINE := START + PLANNED


static func _eval(anchor_boot: String, anchor_mono: int, wall: int, mono: int, now_boot: String) -> Dictionary:
	return TimePolicy.evaluate(PLANNED, START, DEADLINE, anchor_mono, anchor_boot, wall, mono, now_boot)


static func run(t) -> void:
	t.begin("time/same boot")
	var ev := _eval("boot-a", 500, START + 10 * MIN, 500 + 10 * MIN, "boot-a")
	t.eq(ev.decision, TimePolicy.Decision.CONTINUE, "10/25 continue")
	t.eq(ev.remaining_ms, 15 * MIN, "remaining 15m")
	t.eq(ev.elapsed_ms, 10 * MIN, "elapsed 10m")
	t.eq(ev.end_utc_ms, -1, "end -1 while continue")
	t.eq(ev.reanchor, false, "no reanchor same boot")
	t.eq(ev.keys().size() >= 5, true, "result has contract fields")
	var ev_almost := _eval("boot-a", 500, START + PLANNED - 1, 500 + PLANNED - 1, "boot-a")
	t.eq(ev_almost.decision, TimePolicy.Decision.CONTINUE, "1ms before continue")
	t.eq(ev_almost.remaining_ms, 1, "remaining 1ms")
	var ev_done := _eval("boot-a", 500, START + PLANNED, 500 + PLANNED, "boot-a")
	t.eq(ev_done.decision, TimePolicy.Decision.COMPLETE, "at deadline complete")
	t.eq(ev_done.remaining_ms, 0, "remaining 0")
	t.eq(ev_done.end_utc_ms, DEADLINE, "end = deadline")
	t.eq(ev_done.reanchor, false, "no reanchor on complete")

	t.begin("time/same boot wall jumps ignored")
	var ev_fwd := _eval("boot-a", 500, START + 3 * 60 * MIN, 500 + 5 * MIN, "boot-a")
	t.eq(ev_fwd.decision, TimePolicy.Decision.CONTINUE, "wall forward does not complete")
	t.eq(ev_fwd.remaining_ms, 20 * MIN, "remaining from mono")
	t.eq(ev_fwd.reanchor, false, "no reanchor")
	var ev_back := _eval("boot-a", 500, START - 2 * 60 * MIN, 500 + PLANNED, "boot-a")
	t.eq(ev_back.decision, TimePolicy.Decision.COMPLETE, "wall backward does not extend")
	t.eq(ev_back.end_utc_ms, DEADLINE, "end = deadline not wall")
	var ev_overtime := _eval("boot-a", 500, START + PLANNED + 5 * MIN, 500 + PLANNED + 5 * MIN, "boot-a")
	t.eq(ev_overtime.decision, TimePolicy.Decision.COMPLETE, "overtime complete")
	t.eq(ev_overtime.end_utc_ms, DEADLINE, "overtime end stays deadline")

	t.begin("time/reboot after deadline")
	var ev_late := _eval("boot-a", 500, DEADLINE + 5 * MIN, 42, "boot-b")
	t.eq(ev_late.decision, TimePolicy.Decision.COMPLETE, "reboot past deadline completes")
	t.eq(ev_late.end_utc_ms, DEADLINE, "end = deadline (no +5m)")
	t.eq(ev_late.remaining_ms, 0, "remaining 0")
	t.eq(ev_late.reanchor, false, "no reanchor")
	var ev_exact := _eval("boot-a", 500, DEADLINE, 42, "boot-b")
	t.eq(ev_exact.decision, TimePolicy.Decision.COMPLETE, "now == deadline completes")

	t.begin("time/reboot before deadline reanchor")
	var ev_before := _eval("boot-a", 500, START + 10 * MIN, 42, "boot-b")
	t.eq(ev_before.decision, TimePolicy.Decision.CONTINUE, "reboot before deadline continue")
	t.eq(ev_before.remaining_ms, 15 * MIN, "remaining = deadline - wall")
	t.eq(ev_before.elapsed_ms, 10 * MIN, "elapsed from wall")
	t.eq(ev_before.end_utc_ms, -1, "end -1")
	t.eq(ev_before.reanchor, true, "reanchor requested")
	var ev_start := _eval("boot-a", 500, START, 42, "boot-b")
	t.eq(ev_start.decision, TimePolicy.Decision.CONTINUE, "now == start continue")
	t.eq(ev_start.remaining_ms, PLANNED, "remaining planned")

	t.begin("time/reboot clock rollback -> clock anomaly cancel")
	var ev_roll := _eval("boot-a", 500, START - 1, 42, "boot-b")
	t.eq(ev_roll.decision, TimePolicy.Decision.CANCEL_CLOCK_ANOMALY, "wall < start cancels")
	t.eq(ev_roll.end_utc_ms, START, "end = start (no minutes credited)")
	t.eq(ev_roll.remaining_ms, 0, "remaining 0")
	t.eq(ev_roll.reanchor, false, "no reanchor")
	var ev_roll2 := _eval("boot-a", 500, START - 60 * MIN, 42, "boot-b")
	t.eq(ev_roll2.decision, TimePolicy.Decision.CANCEL_CLOCK_ANOMALY, "large rollback cancels")

	t.begin("time/unknown boot id conservative UTC")
	var ev_unknown_anchor := _eval("unknown", 500, START + 10 * MIN, 500 + 10 * MIN, "boot-a")
	t.eq(ev_unknown_anchor.decision, TimePolicy.Decision.CONTINUE, "unknown anchor uses UTC path")
	t.eq(ev_unknown_anchor.remaining_ms, 15 * MIN, "remaining UTC")
	t.eq(ev_unknown_anchor.reanchor, true, "reanchor on UTC continue")
	var ev_unknown_now := _eval("boot-a", 500, DEADLINE, 500 + PLANNED, "unknown")
	t.eq(ev_unknown_now.decision, TimePolicy.Decision.COMPLETE, "unknown now boot completes by UTC")
	t.eq(ev_unknown_now.end_utc_ms, DEADLINE, "end deadline")
	var ev_unknown_roll := _eval("boot-a", 500, START - 1, 0, "unknown")
	t.eq(ev_unknown_roll.decision, TimePolicy.Decision.CANCEL_CLOCK_ANOMALY, "unknown now with rollback cancels")

	t.begin("time/monotonic rollback same boot id")
	var ev_mono_reset := _eval("boot-a", 500, START + 10 * MIN, 100, "boot-a")
	t.eq(ev_mono_reset.decision, TimePolicy.Decision.CONTINUE, "mono reset falls back to UTC")
	t.eq(ev_mono_reset.reanchor, true, "reanchor after mono reset")
	t.eq(ev_mono_reset.remaining_ms, 15 * MIN, "remaining by UTC deadline")
	var ev_mono_reset_done := _eval("boot-a", 500, DEADLINE, 100, "boot-a")
	t.eq(ev_mono_reset_done.decision, TimePolicy.Decision.COMPLETE, "mono reset past deadline completes")

	t.begin("time/evaluate_session wrapper")
	var clock := FakeClock.new()
	var session := {
		"planned_ms": PLANNED, "start_utc_ms": START, "deadline_utc_ms": DEADLINE,
		"monotonic_anchor_ms": clock.mono_value, "boot_id": clock.boot,
	}
	clock.wall_ms = START + 5 * MIN
	clock.mono_value += 5 * MIN
	var wrapped := TimePolicy.evaluate_session(session, clock)
	t.eq(wrapped.decision, TimePolicy.Decision.CONTINUE, "wrapper continue")
	t.eq(wrapped.remaining_ms, 20 * MIN, "wrapper remaining")
	clock.boot = "boot-b"
	var wrapped_reboot := TimePolicy.evaluate_session(session, clock)
	t.eq(wrapped_reboot.reanchor, true, "wrapper detects boot change")
	t.eq(wrapped_reboot.remaining_ms, 20 * MIN, "wrapper remaining unchanged by boot change alone")

	t.begin("time/zero planned harmless")
	var zero := TimePolicy.evaluate(0, START, START, 0, "boot-a", START, 0, "boot-a")
	t.eq(zero.remaining_ms, 0, "zero planned remaining 0")
