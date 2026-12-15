// The version manager must start on a machine without Bun, Bend or Node.
// Embed the same POSIX installer used for the initial download.
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "installer.h"

int main(int argc, char **argv) {
    char **args = calloc((size_t)argc + 6, sizeof(char *));
    if (!args) return 1;
    setenv("BWF_LAUNCHER", argv[0], 1);
    args[0] = "sh";
    args[1] = "-c";
    args[2] = installer;
    args[3] = "bwf";
    args[4] = "--launch";
    args[5] = VERSION;
    for (int i = 1; i < argc; ++i) args[i + 5] = argv[i];
    execv("/bin/sh", args);
    perror("bwf");
    return 1;
}
