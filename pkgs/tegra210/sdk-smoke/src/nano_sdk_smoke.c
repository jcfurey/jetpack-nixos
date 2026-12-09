// SPDX-License-Identifier: GPL-2.0-only
// Deliberately inert external module for validating the Nano Kbuild SDK.
#include <linux/init.h>
#include <linux/module.h>

static int sdk_marker = 210;
module_param(sdk_marker, int, 0444);
MODULE_PARM_DESC(sdk_marker, "Read-only Nano SDK test marker");

static int __init nano_sdk_smoke_init(void)
{
    pr_info("nano_sdk_smoke: external module initialized\n");
    return 0;
}

static void __exit nano_sdk_smoke_exit(void)
{
    pr_info("nano_sdk_smoke: external module removed\n");
}

module_init(nano_sdk_smoke_init);
module_exit(nano_sdk_smoke_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Inert external module for Nano Kbuild SDK acceptance");
