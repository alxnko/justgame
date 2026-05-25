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
