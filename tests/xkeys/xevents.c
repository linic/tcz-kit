/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
 */

/*
 * xevents: a window named NAME that prints, one line each, the key,
 * button and motion events it gets, for tests/xkeys/run.sh:
 *
 *   key TEXT KEYSYM STATE        TEXT is what XLookupString makes of
 *                                it (^D for Control+d), KEYSYM its
 *                                keysym's name
 *   press BUTTON X Y STATE       a ButtonPress, at X, Y in the window
 *   release BUTTON X Y STATE
 *   motion X Y STATE             a MotionNotify
 *
 * STATE is the event's state in hexadecimal: Shift 1, Control 4,
 * Mod1 8, Button1 100, Button2 200, Button3 400. Key releases aren't
 * printed. It runs until it's killed; each line is flushed.
 *
 * usage: xevents NAME
 * Compile: gcc -O2 -Wall -o xevents xevents.c -lX11
 */

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv)
{
	Display *display;
	Window window;
	XEvent event;

	if (argc != 2) {
		fprintf(stderr, "usage: xevents NAME\n");
		return 1;
	}
	display = XOpenDisplay(NULL);
	if (display == NULL) {
		fprintf(stderr, "xevents: can't open the display\n");
		return 1;
	}
	window = XCreateSimpleWindow(display, DefaultRootWindow(display), 0, 0, 200, 100, 0, 0, 0);
	XStoreName(display, window, argv[1]);
	XSelectInput(display, window,
		     KeyPressMask | ButtonPressMask | ButtonReleaseMask | PointerMotionMask);
	XMapWindow(display, window);
	XSync(display, False);
	printf("ready\n");
	fflush(stdout);
	for (;;) {
		XNextEvent(display, &event);
		if (event.type == KeyPress) {
			char text[16], *c;
			KeySym keysym = NoSymbol;
			int length = XLookupString(&event.xkey, text, sizeof text - 1, &keysym, NULL);
			const char *name = XKeysymToString(keysym);

			text[length < 0 ? 0 : length] = '\0';
			/* A control character as ^X, a space as "space": one word. */
			if (length == 1 && (unsigned char)text[0] < 0x20) {
				text[2] = '\0';
				text[1] = text[0] + '@';
				text[0] = '^';
			}
			for (c = text; *c != '\0'; c++)
				if (*c == ' ')
					*c = '_';
			printf("key %s %s %x\n", length > 0 ? text : "-", name ? name : "-", event.xkey.state);
		} else if (event.type == ButtonPress || event.type == ButtonRelease) {
			printf("%s %u %d %d %x\n", event.type == ButtonPress ? "press" : "release",
			       event.xbutton.button, event.xbutton.x, event.xbutton.y, event.xbutton.state);
		} else if (event.type == MotionNotify) {
			printf("motion %d %d %x\n", event.xmotion.x, event.xmotion.y, event.xmotion.state);
		}
		fflush(stdout);
	}
}
