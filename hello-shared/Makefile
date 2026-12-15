CROSS_COMPILE ?=
CC := $(CROSS_COMPILE)gcc

CPPFLAGS ?=
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Wpedantic
LDFLAGS ?=
LDLIBS ?=

TARGET := hello
LIBRARY := libmessage.so
OBJECTS := main.o message.o

.PHONY: all clean

all: $(TARGET) $(LIBRARY)

$(TARGET): main.o $(LIBRARY)
	$(CC) $(LDFLAGS) -o $@ main.o -L. -lmessage -Wl,-rpath,'$$ORIGIN' $(LDLIBS)

$(LIBRARY): message.o
	$(CC) -shared $(LDFLAGS) -Wl,-soname,$(LIBRARY) -o $@ $^ $(LDLIBS)

main.o: main.c message.h
	$(CC) $(CPPFLAGS) $(CFLAGS) -c -o $@ main.c

message.o: message.c message.h
	$(CC) $(CPPFLAGS) $(CFLAGS) -fPIC -c -o $@ message.c

clean:
	$(RM) $(TARGET) $(LIBRARY) $(OBJECTS)
