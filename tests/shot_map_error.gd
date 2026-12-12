extends SceneTree
## Знімок екрана помилки карти: godot --path . -s tests/shot_map_error.gd -- --map=res://data/немає.json
func _initialize() -> void:
    root.add_child(load("res://main.tscn").instantiate())
    for i in 5:
        await process_frame
    root.get_texture().get_image().save_png(OS.get_environment("SHOT"))
    quit()
