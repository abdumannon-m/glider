"""Isolated board. Only hit-tested mouse coordinates arrive from Glider."""
import datetime
import json
from pathlib import Path
import re
import subprocess
import sys
import time

import chess
import chess.pgn

engine = "/System/Applications/Chess.app/Contents/Resources/sjeng.ChessEngine"
board = chess.Board()
selected = None
pgn = Path("game.pgn")
if pgn.exists():
    raise FileExistsError(pgn)


def opponent():
    assert board.turn == chess.BLACK
    with subprocess.Popen([engine], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True) as proc:
        proc.stdin.write(f"xboard\nprotover 2\nnew\neasy\nforce\nsetboard {board.fen()}\ngo\n")
        proc.stdin.flush()
        time.sleep(0.55)
        output = proc.communicate("?\nquit\n", timeout=6)[0]
    move = re.findall(r"^move ([a-h][1-8][a-h][1-8][qrnb]?)", output, re.M)[-1]
    board.push_uci(move)


def show(message=""):
    end = board.outcome(claim_draw=True)
    status = (end.termination.name.replace("_", " ").title() + "   " + end.result()
              if end else "White to move" + ("  •  Check" if board.is_check() else ""))
    if message:
        status += "  •  " + message
    game = chess.pgn.Game.from_board(board)
    game.headers.update(Date=datetime.date.today().strftime("%Y.%m.%d"),
                        Event="Glider vision practice", White="Glider " + sys.argv[1],
                        Black="Sjeng", Result=end.result() if end else "*")
    if end:
        game.headers["Termination"] = end.termination.name
    pgn.write_text(str(game) + "\n\n")
    highlights = []
    if board.move_stack:
        highlights = [board.peek().from_square ^ 56, board.peek().to_square ^ 56]
    position = "".join(str(board.piece_at(i ^ 56) or ".") for i in range(64))
    scores = board.root().variation_san(board.move_stack).split()
    print(json.dumps(dict(status=status, squares=position, recent=" ".join(scores[-12:]),
                          highlights=highlights, selected=None if selected is None else selected ^ 56,
                          finished=bool(end))), flush=True)


show()
for line in sys.stdin:
    assert board.turn == chess.WHITE and not board.is_game_over(claim_draw=True)
    points = [i ^ 56 for i in json.loads(line)]
    if len(points) == 1 and selected is None:
        if board.color_at(points[0]) == chess.WHITE:
            selected = points[0]
        show("Select destination" if selected is not None else "Invalid selection")
        continue
    a, b = points if len(points) == 2 else (selected, points[0])
    selected = None
    try:
        # Like an auto-queen board, default promotion to queen.
        move = board.find_move(a, b)
    except chess.IllegalMoveError:
        show("Illegal move")
        continue
    board.push(move)
    if not board.is_game_over(claim_draw=True):
        opponent()
    show()
