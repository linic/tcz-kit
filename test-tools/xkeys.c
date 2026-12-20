/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
 */

/*
 * xkeys: press keys, type text and click in a window, found by its
 * name, for a package's test. A package compiles it in its image
 * and lists the program in TEST_FILES (writing-a-package.md, section
 * 5); it isn't part of any extension. It needs Xlib (libX11-dev in
 * the image, libX11 in Tiny Core, which Xvesa's tree brings).
 *
 * Moved here from crispy-doom-tcz, which took it from
 * ultimate-stunts-tcz's test/xkeys.c and added two things for a game
 * that reads the keyboard's state on every tic: a key can be held
 * (KEY:MILLISECONDS), and the window gets the input focus first: SDL2
 * delivers keys to the window it thinks has the focus, and without a
 * window manager nobody else gives it. A key without :HOLD is held
 * 50 ms, as before.
 *
 * Why not xdotool: 17.x's xdotool dies with "Segmentation fault" on
 * Xvesa, at every command, even "xdotool version". This needs only
 * Xlib: it finds the window whose WM_NAME is NAME and sends it a
 * KeyPress and a KeyRelease for each key with XSendEvent, which needs
 * no extension (no XTEST, no XKB).
 *
 * Each press gets its own time, a second after the one before: SDL
 * takes a release followed by a press of the same key at the same
 * time for auto-repeat, and the events can pile up while a slow game
 * draws a frame.
 *
 * Modifiers (from 1991-tcz, whose test types at a shell): a KEY can
 * start with Shift+, Control+ (or Ctrl+) and Alt+ (Mod1), in any
 * number: Control+d, Shift+Tab. A keysym that is on its key's shifted
 * level gets Shift by itself: A, greater, exclam, colon. Each modifier
 * is pressed before the key and released after it, with the key's
 * events carrying its mask in their state, as a real keyboard's do:
 * XLookupString and SDL read the state, some programs follow the
 * modifier keys' own events.
 *
 * A window that closes on a key (Escape that quits) is gone before
 * that key's release: the release's BadWindow is expected then, and
 * not printed. A window gone before a key is pressed is an error.
 *
 * Text (a test that types commands at a shell, as 1991-tcz's does):
 * text:TEXT types TEXT, one key a character, each held 50 ms and -c
 * milliseconds apart (100 by default), then waits -d like any key.
 * A character's keysym is its code point (Latin-1), or 0x01000000
 * plus it (the rest of Unicode), as X's keysymdef.h says; Shift comes
 * by itself as above (A, >, |). A newline is Return, a tab Tab. A
 * character this keyboard has no key for is printed, skipped, and
 * makes the exit status 1. Everything after "text:" is the text,
 * colons and pluses included: "text:cargate --open mars" Return.
 *
 * QEMU's names: a key that isn't an X keysym is
 * looked up as QEMU names it (ret, esc, spc, pgup, kp_enter), in the
 * table lib/keys.tsv that tcz_keys reads too, and a modifier can be
 * QEMU's, joined with '-': ctrl-d, shift-tab, alt-x. So a test can
 * use one name for a key on the console and in X. "up" alone is the
 * Up arrow; "up:X,Y" is still the mouse button's release.
 *
 * The mouse (a program that takes clicks, as 1991-tcz's car designer):
 * move:X,Y, click:X,Y[:BUTTON], and down:X,Y[:BUTTON] then up:X,Y
 * [:BUTTON] for a drag, with move:s between them. X, Y are in the
 * window, from its top left corner; BUTTON is 1 (left, the default),
 * 2 (middle), 3 (right), 4 and 5 (the wheel, up and down). Modifiers
 * go before, as for a key: Control+click:120,80. Each moves the
 * server's pointer there (XWarpPointer, core X: a program that asks
 * where the pointer is gets that, and the server sends its own motion
 * event) and sends a MotionNotify, then the ButtonPress and
 * ButtonRelease, the way the keys are sent, with the buttons held
 * (down: until its up:) in every event's state. A click holds its
 * button 50 ms.
 *
 * usage: xkeys [-d MILLISECONDS] [-c MILLISECONDS] NAME ACTION...
 *   ACTION  KEY[:HOLD], text:TEXT, move:X,Y, click:X,Y[:BUTTON],
 *           down:X,Y[:BUTTON], up:X,Y[:BUTTON]
 *   KEY     [MODIFIER+]... a keysym name: Down, Up, Return, Escape, y,
 *           A, greater, F10, Control+d, ...
 *   HOLD    milliseconds between the press and the release, 50 by
 *           default: Doom looks at which keys are down 35 times a
 *           second, so a key it should act on in a game (walking) is
 *           held, while menus act on the press itself
 *   -d      the pause after each action, 2000 by default
 *   -c      the pause between the characters of a text:, 100 by
 *           default
 * It waits up to 60 s for the window. Exit status 0 when every action
 * was sent, 1 otherwise.
 *
 * Compile (in the package's image): gcc -O2 -Wall -o xkeys xkeys.c -lX11
 */

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* Set by the error handler: XSendEvent to a window that's gone. */
static int window_gone;

/* Xlib's default handler prints the error and exits. A BadWindow is
 * the window closing (a key that quits); anything else is printed. */
static int on_error(Display *display, XErrorEvent *error)
{
	char text[128];

	if (error->error_code == BadWindow) {
		window_gone = 1;
		return 0;
	}
	XGetErrorText(display, error->error_code, text, sizeof text);
	fprintf(stderr, "xkeys: X error: %s (request %d)\n", text, error->request_code);
	return 0;
}

/* The window named NAME under WINDOW (WINDOW itself included), or 0. */
static Window find(Display *display, Window window, const char *name)
{
	char *window_name = NULL;
	Window root, parent, *children = NULL, found = 0;
	unsigned int count, i;

	if (XFetchName(display, window, &window_name) && window_name != NULL) {
		int match = strcmp(window_name, name) == 0;
		XFree(window_name);
		if (match)
			return window;
	}
	if (!XQueryTree(display, window, &root, &parent, &children, &count))
		return 0;
	for (i = 0; i < count && found == 0; i++)
		found = find(display, children[i], name);
	if (children != NULL)
		XFree(children);
	return found;
}

static void send(Display *display, Window window, int type, KeyCode code, unsigned int state,
		 Time time)
{
	XKeyEvent event;

	memset(&event, 0, sizeof event);
	event.type = type;
	event.display = display;
	event.window = window;
	event.root = DefaultRootWindow(display);
	event.subwindow = None;
	event.time = time;
	event.x = event.y = event.x_root = event.y_root = 1;
	event.same_screen = True;
	event.keycode = code;
	event.state = state;
	XSendEvent(display, window, True, type == KeyPress ? KeyPressMask : KeyReleaseMask,
		   (XEvent *)&event);
	/* Now, not later: an error belongs to this event. */
	XSync(display, False);
}

/* Whether KEY's first LENGTH characters are a QEMU modifier's name:
 * only those make a '-' a separator, so "move:-5,10" stays whole. */
static int qemu_modifier(const char *key, size_t length)
{
	static const char *const names[] = { "shift", "shift_r", "ctrl", "ctrl_r", "alt", "alt_r" };
	size_t i;

	for (i = 0; i < sizeof names / sizeof names[0]; i++)
		if (strlen(names[i]) == length && strncmp(key, names[i], length) == 0)
			return 1;
	return 0;
}

/* The modifiers a KEY names ("Control+Shift+a"): their masks and key
 * codes, in order. Returns the keysym name after them, or NULL for a
 * modifier this doesn't know. */
static const char *modifiers(Display *display, char *key, unsigned int *mask, KeyCode *codes,
			     unsigned int *masks, int *count)
{
	static const struct {
		const char *name, *qemu, *qemu_r;
		unsigned int mask;
		KeySym keysym;
	} known[] = {
		{ "Shift", "shift", "shift_r", ShiftMask, XK_Shift_L },
		{ "Control", "ctrl", "ctrl_r", ControlMask, XK_Control_L },
		{ "Ctrl", "ctrl", NULL, ControlMask, XK_Control_L },
		{ "Alt", "alt", "alt_r", Mod1Mask, XK_Alt_L },
	};
	char *plus;
	size_t i;

	*mask = 0;
	*count = 0;
	/* The plus key is "plus" (Shift+plus); a "+" first or last isn't
	 * a separator. A QEMU name ("ctrl-c", "shift-tab": tcz_keys's
	 * names, lib/keys.tsv) joins with '-', which no keysym holds. */
	while (((plus = strchr(key, '+')) != NULL && plus != key && plus[1] != '\0')
	       || ((plus = strchr(key, '-')) != NULL && plus != key && plus[1] != '\0'
		   && qemu_modifier(key, (size_t)(plus - key)))) {
		*plus = '\0';
		for (i = 0; i < sizeof known / sizeof known[0]; i++)
			if (strcmp(key, known[i].name) == 0 || strcmp(key, known[i].qemu) == 0
			    || (known[i].qemu_r != NULL && strcmp(key, known[i].qemu_r) == 0))
				break;
		if (i == sizeof known / sizeof known[0]) {
			fprintf(stderr, "xkeys: no modifier '%s' (Shift, Control, Ctrl, Alt, or QEMU's shift, ctrl, alt)\n", key);
			return NULL;
		}
		if ((*mask & known[i].mask) == 0 && *count < 4) {
			*mask |= known[i].mask;
			masks[*count] = known[i].mask;
			codes[(*count)++] = XKeysymToKeycode(display, known[i].keysym);
		}
		key = plus + 1;
	}
	return key;
}

/* Whether KEYSYM is only on the shifted level of CODE (A, greater):
 * then it takes Shift, which the caller adds. */
static int shifted(Display *display, KeyCode code, KeySym keysym)
{
	int per = 0, result;
	KeySym *syms = XGetKeyboardMapping(display, code, 1, &per);

	if (syms == NULL)
		return 0;
	result = per > 1 && syms[0] != keysym && syms[1] == keysym;
	XFree(syms);
	return result;
}

/* What every event goes to, and the time of the next one. */
static Display *display;
static Window window;
static Time event_time = 1000;
/* The mouse buttons held down (down:, until its up:), as their masks:
 * the state of every event after the press. */
static unsigned int buttons_held;

/* A KEY's modifiers, from modifiers(): pressed before the key or the
 * button, released after it. Shift that the keysym needs is added. */
struct mods {
	unsigned int mask;
	int count;
	KeyCode codes[5];
	unsigned int masks[5];
};

/* Modifiers down, in order; returns the state they make. An event's
 * state is the modifiers down before it, as the X server would say. */
static unsigned int mods_down(const struct mods *m)
{
	unsigned int state = 0;
	int i;

	for (i = 0; i < m->count; i++) {
		if (m->codes[i] != 0)
			send(display, window, KeyPress, m->codes[i], state, event_time);
		state |= m->masks[i];
	}
	return state;
}

/* Modifiers up, in the other order. */
static void mods_up(const struct mods *m, unsigned int state, Time time)
{
	int i;

	for (i = m->count - 1; i >= 0; i--) {
		if (m->codes[i] != 0)
			send(display, window, KeyRelease, m->codes[i], state, time);
		state &= ~m->masks[i];
	}
}

/* Shift added to M's modifiers, unless a Shift+ named it already. */
static void add_shift(struct mods *m)
{
	int i;

	for (i = 0; i < m->count && m->masks[i] != ShiftMask; i++)
		;
	if (i == m->count && m->count < 5) {
		m->masks[m->count] = ShiftMask;
		m->codes[m->count++] = XKeysymToKeycode(display, XK_Shift_L);
	}
	m->mask |= ShiftMask;
}

/* Press KEYSYM for HOLD milliseconds, with M's modifiers (and Shift if
 * the keysym is on its key's shifted level). Returns 0, or 1 when this
 * keyboard has no key for it. */
static int press_key(KeySym keysym, const char *what, struct mods *m, int hold)
{
	KeySym lower, upper;
	KeyCode code = keysym == NoSymbol ? 0 : XKeysymToKeycode(display, keysym);
	unsigned int state;

	/* A keymap that lists a letter's key by its lower case only. */
	if (code == 0 && keysym != NoSymbol) {
		XConvertCase(keysym, &lower, &upper);
		if (keysym == upper && lower != upper && (code = XKeysymToKeycode(display, lower)) != 0)
			add_shift(m);
	} else if (code != 0 && shifted(display, code, keysym)) {
		add_shift(m);
	}
	if (code == 0) {
		fprintf(stderr, "xkeys: no key '%s' on this keyboard\n", what);
		return 1;
	}
	state = mods_down(m);
	send(display, window, KeyPress, code, state, event_time);
	usleep(hold * 1000);
	send(display, window, KeyRelease, code, state, event_time + hold);
	mods_up(m, state, event_time + hold);
	event_time += hold + 1000;
	return 0;
}

/* The keysym that types the character at *TEXT (UTF-8), and *TEXT moved
 * past it; NoSymbol for one that isn't typed (a control character, a
 * broken UTF-8 sequence). Latin-1's keysyms are their code points, the
 * rest of Unicode's are 0x01000000 plus theirs (X's keysymdef.h). */
static KeySym next_keysym(const char **text)
{
	const unsigned char *p = (const unsigned char *)*text;
	unsigned long c;
	int more, i;

	if (p[0] < 0x80) {
		c = p[0];
		more = 0;
	} else if ((p[0] & 0xe0) == 0xc0) {
		c = p[0] & 0x1f;
		more = 1;
	} else if ((p[0] & 0xf0) == 0xe0) {
		c = p[0] & 0x0f;
		more = 2;
	} else if ((p[0] & 0xf8) == 0xf0) {
		c = p[0] & 0x07;
		more = 3;
	} else {
		*text += 1;
		return NoSymbol;
	}
	for (i = 1; i <= more; i++) {
		if ((p[i] & 0xc0) != 0x80) {
			*text += i;
			return NoSymbol;
		}
		c = c << 6 | (p[i] & 0x3f);
	}
	*text += 1 + more;
	if (c == '\n')
		return XK_Return;
	if (c == '\t')
		return XK_Tab;
	if (c < 0x20 || (c >= 0x7f && c < 0xa0))
		return NoSymbol;
	return c < 0x100 ? (KeySym)c : (KeySym)(0x01000000 | c);
}

/* Type TEXT, one key a character, each held 50 ms, PAUSE milliseconds
 * apart. Returns the number of characters it couldn't type. */
static int type_text(const char *text, int pause)
{
	int missing = 0;

	while (*text != '\0') {
		const char *character = text;
		struct mods none = { 0, 0, { 0 }, { 0 } };
		KeySym keysym = next_keysym(&text);
		char what[16];

		snprintf(what, sizeof what, "%.*s", (int)(text - character), character);
		if (keysym == NoSymbol) {
			fprintf(stderr, "xkeys: can't type the character '%s'\n", what);
			missing++;
			continue;
		}
		missing += press_key(keysym, what, &none, 50);
		usleep(pause * 1000);
	}
	return missing;
}

/* X, Y in the window as the screen's coordinates. */
static void root_xy(int x, int y, int *root_x, int *root_y)
{
	Window child;

	if (!XTranslateCoordinates(display, window, DefaultRootWindow(display), x, y, root_x, root_y,
				   &child)) {
		*root_x = x;
		*root_y = y;
	}
}

/* The pointer to X, Y in the window: XWarpPointer moves the server's
 * own pointer (a program that asks where it is, XQueryPointer, gets
 * that, and the server sends the window its motion event), and a
 * MotionNotify is sent as well, as the keys are, for a program that
 * only reads events sent to it. */
static void move_to(int x, int y, unsigned int state)
{
	XMotionEvent event;

	XWarpPointer(display, None, window, 0, 0, 0, 0, x, y);
	memset(&event, 0, sizeof event);
	event.type = MotionNotify;
	event.display = display;
	event.window = window;
	event.root = DefaultRootWindow(display);
	event.subwindow = None;
	event.time = event_time;
	event.x = x;
	event.y = y;
	root_xy(x, y, &event.x_root, &event.y_root);
	event.state = state | buttons_held;
	event.is_hint = NotifyNormal;
	event.same_screen = True;
	XSendEvent(display, window, True,
		   PointerMotionMask | ButtonMotionMask | Button1MotionMask | Button2MotionMask |
			   Button3MotionMask | Button4MotionMask | Button5MotionMask,
		   (XEvent *)&event);
	XSync(display, False);
}

/* A ButtonPress or ButtonRelease of BUTTON at X, Y in the window. Its
 * state is the modifiers and the buttons down before it. */
static void send_button(int type, int x, int y, unsigned int button, unsigned int state)
{
	XButtonEvent event;
	unsigned int mask = button >= 1 && button <= 5 ? Button1Mask << (button - 1) : 0;

	memset(&event, 0, sizeof event);
	event.type = type;
	event.display = display;
	event.window = window;
	event.root = DefaultRootWindow(display);
	event.subwindow = None;
	event.time = event_time;
	event.x = x;
	event.y = y;
	root_xy(x, y, &event.x_root, &event.y_root);
	event.state = state | buttons_held;
	event.button = button;
	event.same_screen = True;
	XSendEvent(display, window, True, type == ButtonPress ? ButtonPressMask : ButtonReleaseMask,
		   (XEvent *)&event);
	XSync(display, False);
	if (type == ButtonPress)
		buttons_held |= mask;
	else
		buttons_held &= ~mask;
}

/* move:X,Y, click:X,Y[:BUTTON], down:X,Y[:BUTTON], up:X,Y[:BUTTON],
 * with M's modifiers held around it. Returns 0, or 1 when ARGUMENT
 * isn't one. */
static int pointer(const char *action, const char *argument, struct mods *m)
{
	int x, y, end = 0;
	unsigned int button = 1, state;

	if (sscanf(argument, "%d,%d%n", &x, &y, &end) != 2
	    || (argument[end] != '\0'
		&& (argument[end] != ':' || sscanf(argument + end + 1, "%u", &button) != 1
		    || button < 1 || button > 5))
	    || (strcmp(action, "move") == 0 && argument[end] != '\0')) {
		fprintf(stderr, "xkeys: '%s:%s': expected %s:X,Y%s\n", action, argument, action,
			strcmp(action, "move") == 0 ? "" : "[:BUTTON] (1 to 5)");
		return 1;
	}
	state = mods_down(m);
	move_to(x, y, state);
	if (strcmp(action, "click") == 0 || strcmp(action, "down") == 0)
		send_button(ButtonPress, x, y, button, state);
	if (strcmp(action, "click") == 0)
		usleep(50 * 1000);
	if (strcmp(action, "click") == 0 || strcmp(action, "up") == 0)
		send_button(ButtonRelease, x, y, button, state);
	mods_up(m, state, event_time + 50);
	event_time += 50 + 1000;
	return 0;
}

/* NAME's keysym: X's own name (Return, Escape, a), or else QEMU's
 * (ret, esc, spc: what tcz_keys takes), from the shared table
 * lib/keys.tsv, "KEYSYM QEMU" a line, which the kit puts on the test
 * disk as keys.tsv. TCZ_KEYS_TABLE names it (guest/run.sh sets it);
 * without it, /mnt/sda/keys.tsv. The first line whose QEMU name is
 * NAME wins (Prior before Page_Up). */
static KeySym keysym_of(const char *name)
{
	KeySym keysym = XStringToKeysym(name);
	const char *path = getenv("TCZ_KEYS_TABLE");
	char line[128], x[64], qemu[64];
	FILE *table;

	if (keysym != NoSymbol)
		return keysym;
	table = fopen(path != NULL && *path != '\0' ? path : "/mnt/sda/keys.tsv", "r");
	if (table == NULL)
		return NoSymbol;
	while (fgets(line, sizeof line, table) != NULL) {
		if (line[0] == '#' || sscanf(line, "%63s %63s", x, qemu) != 2)
			continue;
		if (strcmp(qemu, name) == 0) {
			keysym = XStringToKeysym(x);
			break;
		}
	}
	fclose(table);
	return keysym;
}

int main(int argc, char **argv)
{
	int delay = 2000, pause = 100, first = 1, i, tries, status = 0;

	while (argc - first >= 2 && (strcmp(argv[first], "-d") == 0 || strcmp(argv[first], "-c") == 0)) {
		if (argv[first][1] == 'd')
			delay = atoi(argv[first + 1]);
		else
			pause = atoi(argv[first + 1]);
		first += 2;
	}
	if (argc - first < 2) {
		fprintf(stderr, "usage: xkeys [-d MILLISECONDS] [-c MILLISECONDS] NAME ACTION...\n"
				"  ACTION: KEY[:HOLD], text:TEXT, move:X,Y, click:X,Y[:BUTTON],\n"
				"          down:X,Y[:BUTTON], up:X,Y[:BUTTON]\n");
		return 1;
	}
	display = XOpenDisplay(NULL);
	if (display == NULL) {
		fprintf(stderr, "xkeys: can't open the display '%s'\n", XDisplayName(NULL));
		return 1;
	}
	for (tries = 0; tries < 60 && window == 0; tries++) {
		window = find(display, DefaultRootWindow(display), argv[first]);
		if (window == 0)
			sleep(1);
	}
	if (window == 0) {
		fprintf(stderr, "xkeys: no window named '%s'\n", argv[first]);
		return 1;
	}
	/* Without a window manager nobody gives the window the focus, and
	 * SDL2 delivers key events to the window it thinks has it. */
	XSetErrorHandler(on_error);
	XSetInputFocus(display, window, RevertToPointerRoot, CurrentTime);
	XSync(display, False);
	usleep(500 * 1000);
	for (i = first + 1; i < argc; i++) {
		char key[64];
		char *colon, *rest;
		const char *name;
		int hold = 50;
		struct mods m;

		if (window_gone) {
			fprintf(stderr, "xkeys: the window is gone before '%s'\n", argv[i]);
			status = 1;
			break;
		}
		/* text:TEXT first: TEXT may hold a + or a :, which are its own. */
		if (strncmp(argv[i], "text:", 5) == 0) {
			int missing = type_text(argv[i] + 5, pause);

			if (missing > 0)
				status = 1;
			printf("xkeys: text:%s (%d characters not typed) to window 0x%lx\n", argv[i] + 5,
			       missing, (unsigned long)window);
			usleep(delay * 1000);
			continue;
		}
		snprintf(key, sizeof key, "%s", argv[i]);
		name = modifiers(display, key, &m.mask, m.codes, m.masks, &m.count);
		if (name == NULL) {
			status = 1;
			continue;
		}
		/* move:, click:, down:, up: the mouse. */
		colon = strchr(name, ':');
		if (colon != NULL && colon != name) {
			*colon = '\0';
			rest = colon + 1;
			if (strcmp(name, "move") == 0 || strcmp(name, "click") == 0 || strcmp(name, "down") == 0
			    || strcmp(name, "up") == 0) {
				if (pointer(name, rest, &m) != 0)
					status = 1;
				else
					printf("xkeys: %s to window 0x%lx\n", argv[i], (unsigned long)window);
				usleep(delay * 1000);
				continue;
			}
			/* KEY:HOLD */
			*colon = ':';
		}
		colon = strrchr((char *)name, ':');
		if (colon != NULL && colon != name) {
			*colon = '\0';
			hold = atoi(colon + 1);
		}
		if (press_key(keysym_of(name), name, &m, hold) != 0) {
			status = 1;
			continue;
		}
		printf("xkeys: %s (held %d ms) to window 0x%lx\n", argv[i], hold, (unsigned long)window);
		usleep(delay * 1000);
	}
	XCloseDisplay(display);
	return status;
}
