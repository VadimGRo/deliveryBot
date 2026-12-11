class_name GameLog
extends RefCounted
## Простий журнал подій, який показується внизу екрана.

static var lines: Array[String] = []
static var version := 0
static var sim_time := 0.0


static func add(msg: String) -> void:
    var t := int(sim_time)
    lines.append("[color=#8a93a6][%02d:%02d][/color] %s" % [t / 60, t % 60, msg])
    if lines.size() > 200:
        lines.remove_at(0)
    version += 1
    print(msg)


static func clear() -> void:
    lines.clear()
    version += 1
    sim_time = 0.0
