# Code Quality Fix Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix memory leaks by using `queue_free()` and ensure UI consistency by updating question labels after removal.

**Architecture:** 
- Replace `remove_child()` with `queue_free()` in the Editor to ensure nodes are properly cleaned up.
- Implement a `set_label()` method in `qu.gd` for standardized label updates.
- Connect the `removed` signal in `theme.gd` to trigger label updates and use `is_queued_for_deletion()` to filter out nodes being removed.

**Tech Stack:** Godot 4 (GDScript)

---

### Task 1: Update `Editor/qu.gd`

**Files:**
- Modify: `Editor/qu.gd`

- [ ] **Step 1: Add `set_label` function**
Add a method to update the question's label text.

```gdscript
func set_label(p_text: String) -> void:
	labelText = p_text
	if label:
		label.text = labelText
```

- [ ] **Step 2: Replace `remove_child` with `queue_free`**
In `set_type`, replace the `remove_child` calls to prevent memory leaks.

```gdscript
func set_type(index: int) -> void:
	match index:
		0:
			if has_node("AnsList"):
				get_node("AnsList").queue_free()
			if has_node("QuInfo/TrueAns"):
				get_node("QuInfo/TrueAns").queue_free()
			
			if not has_node("AnsText"):
				add_child(type0.instantiate())
		1:
			if has_node("AnsText"):
				get_node("AnsText").queue_free()
			
			if not has_node("QuInfo/TrueAns"):
				$QuInfo.add_child(trueAns.instantiate())
			if not has_node("AnsList"):
				add_child(type1.instantiate())
```

### Task 2: Update `Editor/theme.gd`

**Files:**
- Modify: `Editor/theme.gd`

- [ ] **Step 1: Update `update_qu_labels`**
Modify the function to use `is_queued_for_deletion()` and call `set_label()`.

```gdscript
func update_qu_labels() -> void:
	var i = 1
	for child in qu_list.get_children():
		if child.is_queued_for_deletion():
			continue
		if child.has_method("set_label"):
			child.set_label("Вопрос " + str(i))
			i += 1
```

- [ ] **Step 2: Connect `removed` signal in `_on_add_qu_button_down`**
Ensure `update_qu_labels` is called when a question is removed.

```gdscript
func _on_add_qu_button_down() -> void:
	var qu_inst = qu_scene.instantiate()
	qu_list.add_child(qu_inst)
	qu_inst.removed.connect(update_qu_labels)
	update_qu_labels()
```

- [ ] **Step 3: Connect `removed` signal in `set_data`**
Ensure connections are made when loading data.

```gdscript
func set_data(p_data: Dictionary) -> void:
	tname.text = p_data.get("name", "")
	var questions_data = p_data.get("questions", [])
	
	for child in qu_list.get_children():
		child.queue_free()
		
	for q_data in questions_data:
		var qu_inst = qu_scene.instantiate()
		qu_list.add_child(qu_inst)
		qu_inst.set_data(q_data)
		qu_inst.removed.connect(update_qu_labels)
	
	update_qu_labels()
```

### Task 3: Global Cleanup (Optional but Recommended)

**Files:**
- Modify: `Game/Result.gd`

- [ ] **Step 1: Fix memory leak in `Result.gd`**
Replace `remove_child` with `queue_free`.

```gdscript
func _ready() -> void:
	for n in result.get_children():
		n.queue_free()
```
