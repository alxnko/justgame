# Built-in Demo Datasets Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Create built-in demo datasets and add a "Start Demo" button to the main menu.

**Architecture:** Use a static class `DefaultData` to store embedded datasets. Update the `Game` autoload to handle loading from this class when the "demo" keyword is used. Add a dedicated button in the `Menu` scene for instant demo access.

**Tech Stack:** Godot 4.x (GDScript)

---

### Task 1: Create `global/DefaultData.gd`

**Files:**
- Create: `global/DefaultData.gd`

- [ ] **Step 1: Create the file with high-quality demo data**

```gdscript
class_name DefaultData

static func get_demo_data() -> Array:
	return [
		{
			"name": "General Knowledge",
			"questions": [
				{"text": "What is the capital of France?", "type": 0, "answer": "Paris"},
				{"text": "Which planet is known as the Red Planet?", "type": 0, "answer": "Mars"},
				{"text": "Who wrote 'Romeo and Juliet'?", "type": 0, "answer": "William Shakespeare"},
				{"text": "What is the largest ocean on Earth?", "type": 0, "answer": "Pacific Ocean"},
				{"text": "How many continents are there?", "type": 0, "answer": "7"}
			]
		},
		{
			"name": "Science & Nature",
			"questions": [
				{"text": "What gas do plants absorb from the atmosphere?", "type": 0, "answer": "Carbon dioxide"},
				{"text": "What is the hardest natural substance on Earth?", "type": 0, "answer": "Diamond"},
				{"text": "Which organ in the human body pumps blood?", "type": 0, "answer": "Heart"},
				{"text": "What is the boiling point of water in Celsius?", "type": 0, "answer": "100°C"},
				{"text": "How many bones are in the adult human body?", "type": 0, "answer": "206"}
			]
		},
		{
			"name": "Pop Culture",
			"questions": [
				{"answer": ["Iron Man", "Captain America", "Thor", "Hulk"], "correct": 0, "text": "Who was the first Avenger introduced in the MCU?", "type": 1},
				{"answer": ["The Beatles", "Queen", "ABBA", "Pink Floyd"], "correct": 2, "text": "Which group sang 'Dancing Queen'?", "type": 1},
				{"answer": ["7", "8", "9", "10"], "correct": 1, "text": "How many Harry Potter books are there?", "type": 1},
				{"answer": ["Batman", "Superman", "Spider-Man", "Wonder Woman"], "correct": 2, "text": "Who is Peter Parker?", "type": 1},
				{"answer": ["Hogwarts", "Middle-earth", "Narnia", "Westeros"], "correct": 3, "text": "Where does Game of Thrones take place?", "type": 1}
			]
		}
	]
```

- [ ] **Step 2: Commit**

```bash
git add global/DefaultData.gd
git commit -m "feat: add DefaultData static class with demo datasets"
```

### Task 2: Update `global/game.gd`

**Files:**
- Modify: `global/game.gd`

- [ ] **Step 1: Remove `test` variable and update `openGame`**

- [ ] **Step 2: Commit**

```bash
git add global/game.gd
git commit -m "refactor: update openGame to use DefaultData and remove hardcoded test data"
```

### Task 3: Update `Menu/Menu.gd`

**Files:**
- Modify: `Menu/Menu.gd`

- [ ] **Step 1: Add `_on_DemoButton_down` handler**

- [ ] **Step 2: Commit**

```bash
git add Menu/Menu.gd
git commit -m "feat: add demo button handler to Menu.gd"
```

### Task 4: Update `Menu/Menu.tscn`

**Files:**
- Modify: `Menu/Menu.tscn`

- [ ] **Step 1: Add "Start Demo" button to the scene**

- [ ] **Step 2: Connect signal**

- [ ] **Step 3: Commit**

```bash
git add Menu/Menu.tscn
git commit -m "feat: add Start Demo button to Menu scene"
```
