int main() {
    volatile char *uart = (volatile char *)0x60000000;
    char *msg = "Hello World\n";
    while (*msg) {
        *uart = *msg++;
    }
    return 0;
}
