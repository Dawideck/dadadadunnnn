class_name GameTypes
extends RefCounted

enum ActionType { MOVE, ATTACK, DEFEND, SPELL, ITEM }
enum GameState { EXPLORATION, COMBAT_PLAYER_TURN, COMBAT_ENEMY_TURN, VICTORY, DEFEAT }
enum PlayerTurnPhase { SELECTING_ACTION, SELECTING_TARGET, AWAITING_BEAT_CONFIRM }
enum HitRating { PERFECT, GOOD, MISS }

const GRID_SIZE: int = 8
const BPM: float = 110.0
const BEAT_INTERVAL: float = 60.0 / 110.0
const PERFECT_WINDOW_MS: float = 110.0
const GOOD_WINDOW_MS: float = 220.0
const AGGRO_RANGE: int = 5
