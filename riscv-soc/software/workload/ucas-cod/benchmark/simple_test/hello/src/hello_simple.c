#include "printf.h"
#include "trap.h"

int main(void)
{
	// 测试简单的 printf - 只有字符串和字符
	printf("Hello World!\n");
	printf("Test: %c%c%c\n", 'A', 'B', 'C');
	
	// 测试简单的数字（小数字转换快）
	printf("Number: %d\n", 5);
	
	return 0;
}
