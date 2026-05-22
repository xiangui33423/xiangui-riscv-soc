#include "printf.h"  // 包含puts声明
#include "trap.h"

int main(void)
{
	// 直接调用puts，绕过printf的格式化
	puts("Hello");
	puts("World");

	return 0;
}
