package game

const (
	MapWidth     = 24
	MapHeight    = 18
	StarterMapID = "starter_village"
)

func IsWalkable(x, y int) bool {
	if x <= 0 || y <= 0 || x >= MapWidth-1 || y >= MapHeight-1 {
		return false
	}

	if (x == 8 || x == 13) && (y == 8 || y == 12) {
		return false
	}

	if x >= 3 && x < 7 && y >= 3 && y < 6 {
		return false
	}
	if x >= 16 && x < 20 && y >= 3 && y < 6 {
		return false
	}
	if x >= 3 && x < 6 && y >= 12 && y < 15 {
		return false
	}
	if x >= 17 && x < 21 && y >= 12 && y < 15 {
		return false
	}

	return true
}
