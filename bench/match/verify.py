"""Replay the saved moves, requiring a terminal result from the standard starting position."""
from pathlib import Path
import sys

import chess
import chess.pgn


with Path(sys.argv[1]).open() as f:
    game = chess.pgn.read_game(f)
    if not game or game.errors or chess.pgn.read_game(f):
        raise ValueError("Expected one valid PGN game")
board = chess.Board()
if game.board().fen() != board.fen():
    raise ValueError("Non-standard start")
for move in game.mainline_moves():
    if board.is_game_over(claim_draw=True) or move not in board.legal_moves:
        raise ValueError(f"Unexpected move at ply {board.ply() + 1}")
    board.push(move)
end = board.outcome(claim_draw=True)
if not end or game.headers["Result"] != end.result() or game.headers["Termination"] != end.termination.name:
    raise ValueError("No verified terminal result")
print(f"PASS {board.ply()} legal plies, {end.termination.name}, {end.result()}")
