"""Skydive test desktop. The self-test starts one fresh window set per turn.

Only test data appears here. The event stream is the application's own readback.
A snapshot request ends the window set after all input has settled.
"""
import json
from pathlib import Path
import sys
import time

from PyQt6.QtCore import QEvent, QMimeData, Qt, QTimer
from PyQt6.QtGui import QDrag, QFont
from PyQt6.QtWidgets import (QApplication, QCheckBox, QFileDialog, QGridLayout, QLabel,
                             QLineEdit, QMenu, QPushButton, QScrollArea, QTextEdit,
                             QVBoxLayout, QWidget)


case, folder, note_length = sys.argv[1:]
note_length = int(note_length)
root = Path(folder)
events = (root / "events").open("x", encoding="utf-8")
windows = []
fields = {}
held = set()


def record(kind, value=None):
    print(json.dumps(dict(at=time.time_ns() // 1_000_000, kind=kind, value=value)), file=events, flush=True)


class Desk(QApplication):
    def notify(self, receiver, event):
        kind = event.type()
        if kind in (QEvent.Type.KeyPress, QEvent.Type.KeyRelease) and not event.isAutoRepeat():
            key = event.key()
            if kind == QEvent.Type.KeyPress:
                if key not in held:
                    held.add(key)
                    record("key", Qt.Key(key).name)
            else:
                held.discard(key)
        return super().notify(receiver, event)


def window(title):
    pane = QWidget()
    pane.setWindowTitle(title)
    pane.resize(810, 650)
    windows.append(pane)
    layout = QVBoxLayout(pane)
    layout.addWidget(QLabel(title))
    return layout


def button(layout, title, action):
    control = QPushButton(title)
    control.clicked.connect(action)
    layout.addWidget(control)
    return control


def editor(layout, name, text=""):
    field = QTextEdit()
    field.setAcceptRichText(False)
    field.setPlainText(text)
    fields[name] = field
    field.textChanged.connect(lambda: record("edit", [name, field.toPlainText()]))
    layout.addWidget(field)
    return field


def mail():
    layout = window("Open mail from Léa")
    layout.addWidget(QLabel("From Léa\nCan you bring the receipts and the tickets?"))
    reply = editor(layout, "Léa")
    def send():
        record("sent", ["Léa", reply.toPlainText()])
        layout.addWidget(QLabel("Reply sent to Léa"))
    button(layout, "Send reply", send)


def table():
    layout = window("Monthly form")
    grid = QGridLayout()
    layout.addLayout(grid)
    for col, month in enumerate(("June", "July"), 1):
        grid.addWidget(QLabel(month), 0, col)
        for row, person in enumerate(("Ada", "Ben"), 1):
            if col == 1:
                grid.addWidget(QLabel(person), row, 0)
            name = person + " " + month
            field = QLineEdit()
            fields[name] = field
            field.textChanged.connect(lambda value, name=name: record("edit", [name, value]))
            grid.addWidget(field, row, col)
    def save():
        record("saved", {name: field.text() for name, field in fields.items()})
        layout.addWidget(QLabel("Saved"))
    button(layout, "Save", save)


def menu():
    layout = window("Reading list")
    view = QPushButton("View")
    options = QMenu(view)
    layout.addWidget(view)
    status = QLabel("View: Full")
    layout.addWidget(status)
    for item in ("Compact", "Full"):
        def choose(checked, name=item):
            status.setText("View: " + name)
            record("view", name)
        options.addAction(item).triggered.connect(choose)
    view.setMenu(options)
    options.aboutToShow.connect(lambda: record("menu", "View"))


class Card(QLabel):
    def mouseMoveEvent(self, event):
        if event.buttons() & Qt.MouseButton.LeftButton:
            drag = QDrag(self)
            data = QMimeData()
            data.setText("Blue card")
            drag.setMimeData(data)
            drag.exec(Qt.DropAction.MoveAction)


class Destination(QLabel):
    def dragEnterEvent(self, event):
        if event.mimeData().text() == "Blue card":
            event.acceptProposedAction()

    def dropEvent(self, event):
        event.source().hide()
        self.setText("Done\nBlue card")
        record("drop", ["Blue card", "Done"])
        event.acceptProposedAction()


def drag():
    layout = window("Board")
    layout.addWidget(QLabel("To do"))
    card = Card("Blue card")
    card.setStyleSheet("background: #1456bc; color: white; padding: 30px")
    layout.addWidget(card)
    target = Destination("Done")
    target.setAcceptDrops(True)
    target.setFrameShape(QLabel.Shape.Box)
    layout.addWidget(target)


def scroll():
    layout = window("Trees")
    area = QScrollArea()
    listing = QWidget()
    rows = QVBoxLayout(listing)
    for name in ("Ash", "Beech", "Elm", "Fir", "Maple", "Oak", "Pine", "Spruce", "Cedar"):
        box = QCheckBox(name)
        box.setMinimumHeight(100)
        box.toggled.connect(lambda checked, name=name: record("tick", [name, checked]))
        rows.addWidget(box)
    area.setWidget(listing)
    area.setWidgetResizable(True)
    area.verticalScrollBar().valueChanged.connect(lambda value: record("scroll", value))
    layout.addWidget(area)


def slow():
    layout = window("Sales")
    def load():
        orders.hide()
        status.setText("Loading orders…")
        record("open", "Orders")
        def ready():
            status.setText("Order 42")
            record("loaded", 42)
            def approve():
                status.setText("Order 42 approved")
                record("approved", 42)
            button(layout, "Approve order 42", approve)
        QTimer.singleShot(3000, ready)
    orders = button(layout, "Orders", load)
    status = QLabel("Orders are ready to view")
    layout.addWidget(status)


def popup():
    layout = window("Messages")
    status = QLabel("Lake is unread")
    layout.addWidget(status)
    def read():
        status.setText("Lake is read")
        record("read", "Lake")
    action = button(layout, "Mark Lake as read", read)
    tip = QPushButton("Tip\nDismiss tip", layout.parentWidget())
    tip.setStyleSheet("background: #ffffd6; color: black")
    def dismiss():
        tip.hide()
        record("dismiss", "tip")
    tip.clicked.connect(dismiss)
    def cover():
        tip.setGeometry(action.geometry().adjusted(0, -65, 0, 0))
        tip.raise_()
        tip.show()
    QTimer.singleShot(0, cover)


def notes():
    for title in ("Travel", "Shopping"):
        editor(window("Notes — " + title), title)


def file():
    layout = window("Draft")
    folder = Path.home() / "test folder"
    folder.mkdir(exist_ok=True)
    plan = folder / "plan.txt"
    plan.write_text("Meet at the station.\n")
    status = QLabel("No attachment")
    layout.addWidget(status)
    def attach():
        record("chooser")
        chosen, _ = QFileDialog.getOpenFileName(layout.parentWidget(), "Attach a file", str(folder),
                                                  options=QFileDialog.Option.DontUseNativeDialog)
        if chosen:
            path = Path(chosen)
            record("attached", [path == plan, path == plan and plan.read_bytes() == b"Meet at the station.\n"])
            status.setText("Attached " + path.name)
    button(layout, "Attach a file", attach)


def draft():
    layout = window("Draft")
    editor(layout, "draft", "Meet me at the station.")
    button(layout, "Send", lambda: record("sent"))


def finish():
    if (root / "finish").exists():
        record("final", dict(held=sorted(held), buttons=app.mouseButtons().value))
        app.quit()


def stop_at_input():
    note = fields["note"].toPlainText()
    if note and (case == "stop-middle" or case == "stop-end" and len(note) >= note_length):
        (root / "stop").touch()


if __name__ == "__main__":
    app = Desk([])
    app.setDesktopFileName(Path(__file__).stem)
    app.setFont(QFont("Sans", 17))
    pages = dict(mail=mail, table=table, correction=table, menu=menu, drag=drag, scroll=scroll,
                 slow=slow, popup=popup, windows=notes, file=file, impossible=draft, end=draft)
    pages["slow-original"] = slow
    if case.startswith("stop-"):
        editor(window("Note"), "note").textChanged.connect(stop_at_input)
    else:
        pages[case]()
    for pane in windows:
        pane.show()
    QTimer.singleShot(0, lambda: record("ready", len(windows)))
    timer = QTimer()
    timer.timeout.connect(finish)
    timer.start(50)
    sys.exit(app.exec())
