#ifndef PLATFORM_SBI_HSM_H
#define PLATFORM_SBI_HSM_H

#include "platform/types.h"

#define SBI_EID_BASE                 0x10ull
#define SBI_EID_HSM                  0x48534dull
#define SBI_LEGACY_CONSOLE_PUTCHAR   0x1ull

#define SBI_SUCCESS                  0ull
#define SBI_ERR_FAILED               (~0ull) /* -1 */
#define SBI_ERR_NOT_SUPP             (~1ull) /* -2 */
#define SBI_ERR_INVALID_PARAM        (~2ull) /* -3 */
#define SBI_ERR_DENIED               (~3ull) /* -4 */
#define SBI_ERR_INVALID_ADDRESS      (~4ull) /* -5 */
#define SBI_ERR_ALREADY_AVAILABLE    (~5ull) /* -6 */

#define SBI_SPEC_VERSION             0x02000000ull

#define SBI_BASE_GET_SPEC_VERSION    0ull
#define SBI_BASE_PROBE_EXTENSION     3ull

#define SBI_HSM_HART_START           0ull
#define SBI_HSM_HART_STOP            1ull
#define SBI_HSM_HART_GET_STATUS      2ull
#define SBI_HSM_HART_SUSPEND         3ull

#define SBI_HSM_STATE_STARTED        0ull
#define SBI_HSM_STATE_STOPPED        1ull
#define SBI_HSM_STATE_START_PENDING  2ull
#define SBI_HSM_STATE_STOP_PENDING   3ull

#define NOC_HSM_PRIMARY_HARTID       0ull
#define NOC_HSM_SECONDARY_HARTID     1ull

#define NOC_HSM_PRIMARY_NODE_ADDR    0x00u
#define NOC_HSM_SECONDARY_NODE_ADDR  0x11u

#define NOC_HSM_START_SEQ            0x1u
#define NOC_HSM_START_TOKEN          0x5AA5u

#define NOC_HSM_START_ADDR_TOKEN     0x0000000080200000ull
#define NOC_HSM_OPAQUE_TOKEN         0x1122334455667788ull

#endif
