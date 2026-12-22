// SPDX-License-Identifier: GPL-2.0+
/*
 * HakiOS's RPMB pipe: the UFS RPMB well-known logical unit (0xC4) through U-Boot's own UFS driver, for the HakiOS loader
 * (xnuloader/loader.c), which relays it to the kernel's QSEE listener (TrustZone's gatekeeper keeps its records in RPMB,
 * as on Android, where qseecomd + librpmb do this with SG_IO).
 *
 * Two calls and nothing else: SECURITY PROTOCOL OUT and SECURITY PROTOCOL IN (protocol 0xEC, protocol specific 0x0001,
 * whole 512-byte frames) to logical unit 0xC4 only. No other unit, opcode or length is reachable through it. The frames
 * are TrustZone's: it builds and checks every MAC and nonce, so nothing here or above ever holds the RPMB key. Which
 * requests are let through (reads, authenticated writes, never key programming) is decided above, in the kernel
 * (drivers/storage/hakios.ufs.c, kern.hakios_rpmb).
 */

#define LOG_CATEGORY LOGC_EFI

#include <dm.h>
#include <efi_loader.h>
#include <log.h>
#include <malloc.h>
#include <scsi.h>
#include <linux/dma-direction.h>

#define EFI_HAKIOS_RPMB_PROTOCOL_GUID \
	EFI_GUID(0x6a3e1f52, 0x8c4b, 0x4d27, 0x9b, 0x61, 0x2f, 0x0e, 0xa4, 0x5c, 0x7d, 0x13)

#define RPMB_WLUN		0xc4
#define RPMB_FRAME		512u
#define RPMB_MAX_FRAMES		64u

struct efi_hakios_rpmb_protocol {
	u64 revision;
	/* frames to the RPMB unit (SECURITY PROTOCOL OUT); *scsi_status 0 = GOOD, 2 = CHECK CONDITION, 0xff = no answer */
	efi_status_t (EFIAPI *send)(struct efi_hakios_rpmb_protocol *this, const void *frames, u32 count, u32 *scsi_status);
	/* frames from it (SECURITY PROTOCOL IN) */
	efi_status_t (EFIAPI *receive)(struct efi_hakios_rpmb_protocol *this, void *frames, u32 count, u32 *scsi_status);
	/* revision 2: the RPMB unit's descriptor (qLogicalBlockCount, bLogicalBlockSize) and the geometry descriptor's
	 * bRPMB_ReadWriteSize -- what Android's librpmb answers TrustZone's RPMB INIT with */
	efi_status_t (EFIAPI *describe)(struct efi_hakios_rpmb_protocol *this, u64 *blocks, u32 *blk_log2, u32 *rw_size);
};

int ufs_hakios_read_desc(struct udevice *scsi_dev, u8 idn, u8 index, u8 *buf, u32 size);

static const efi_guid_t efi_hakios_rpmb_guid = EFI_HAKIOS_RPMB_PROTOCOL_GUID;

/* one SECURITY PROTOCOL command to unit 0xC4 through a bounce buffer; once more if the first answer is not GOOD (the
 * unit's first command after power-up gets a UNIT ATTENTION, which U-Boot's UFS driver reports as a failure) */
static efi_status_t
rpmb_cmd(bool out, void *frames, u32 count, u32 *scsi_status)
{
	struct udevice *dev;
	struct scsi_cmd ccb;
	u8 *bounce;
	u32 len = count * RPMB_FRAME;
	int ret = -EINVAL;

	*scsi_status = 0xff;
	if (!frames || !count || count > RPMB_MAX_FRAMES)
		return EFI_INVALID_PARAMETER;
	if (uclass_first_device_err(UCLASS_SCSI, &dev))
		return EFI_NOT_FOUND;
	bounce = memalign(ARCH_DMA_MINALIGN, len);
	if (!bounce)
		return EFI_OUT_OF_RESOURCES;
	for (int attempt = 0; attempt < 2 && ret; attempt++) {
		memset(&ccb, 0, sizeof(ccb));
		ccb.cmd[0] = out ? 0xb5 : 0xa2;	/* SECURITY PROTOCOL OUT / IN */
		ccb.cmd[1] = 0xec;		/* UFS */
		ccb.cmd[2] = 0x00;		/* protocol specific: RPMB region 0 */
		ccb.cmd[3] = 0x01;
		ccb.cmd[6] = (u8)(len >> 24);
		ccb.cmd[7] = (u8)(len >> 16);
		ccb.cmd[8] = (u8)(len >> 8);
		ccb.cmd[9] = (u8)len;
		ccb.cmdlen = 12;
		ccb.lun = RPMB_WLUN;
		ccb.datalen = len;
		ccb.pdata = bounce;
		ccb.dma_dir = out ? DMA_TO_DEVICE : DMA_FROM_DEVICE;
		if (out)
			memcpy(bounce, frames, len);
		else
			memset(bounce, 0, len);
		ret = scsi_exec(dev, &ccb);
	}
	if (!ret) {
		*scsi_status = 0;
		if (!out)
			memcpy(frames, bounce, len);
	} else {
		*scsi_status = 2;
	}
	free(bounce);
	log_debug("hakios rpmb: %s %u frame(s): %d\n", out ? "out" : "in", count, ret);
	return ret ? EFI_DEVICE_ERROR : EFI_SUCCESS;
}

static efi_status_t EFIAPI
rpmb_send(struct efi_hakios_rpmb_protocol *this, const void *frames, u32 count, u32 *scsi_status)
{
	EFI_ENTRY("%p, %p, %u, %p", this, frames, count, scsi_status);
	return EFI_EXIT(rpmb_cmd(true, (void *)frames, count, scsi_status));
}

static efi_status_t EFIAPI
rpmb_receive(struct efi_hakios_rpmb_protocol *this, void *frames, u32 count, u32 *scsi_status)
{
	EFI_ENTRY("%p, %p, %u, %p", this, frames, count, scsi_status);
	return EFI_EXIT(rpmb_cmd(false, frames, count, scsi_status));
}

static efi_status_t EFIAPI
rpmb_describe(struct efi_hakios_rpmb_protocol *this, u64 *blocks, u32 *blk_log2, u32 *rw_size)
{
	struct udevice *dev;
	u8 unit[0x2d] __aligned(ARCH_DMA_MINALIGN), geo[0x18] __aligned(ARCH_DMA_MINALIGN);
	efi_status_t r = EFI_SUCCESS;

	EFI_ENTRY("%p, %p, %p, %p", this, blocks, blk_log2, rw_size);
	if (!blocks || !blk_log2 || !rw_size)
		return EFI_EXIT(EFI_INVALID_PARAMETER);
	if (uclass_first_device_err(UCLASS_SCSI, &dev))
		return EFI_EXIT(EFI_NOT_FOUND);
	memset(unit, 0, sizeof(unit));
	memset(geo, 0, sizeof(geo));
	if (ufs_hakios_read_desc(dev, 0x2 /* unit */, RPMB_WLUN, unit, sizeof(unit)) ||
	    ufs_hakios_read_desc(dev, 0x7 /* geometry */, 0, geo, sizeof(geo))) {
		r = EFI_DEVICE_ERROR;
	} else {
		*blk_log2 = unit[0x0a];
		*blocks = 0;
		for (int i = 0; i < 8; i++)
			*blocks = *blocks << 8 | unit[0x0b + i];
		*rw_size = geo[0x17];
	}
	return EFI_EXIT(r);
}

static struct efi_hakios_rpmb_protocol hakios_rpmb_protocol = {
	.revision = 2,
	.send = rpmb_send,
	.receive = rpmb_receive,
	.describe = rpmb_describe,
};

efi_status_t efi_hakios_rpmb_register(void)
{
	efi_handle_t handle = NULL;

	return efi_install_multiple_protocol_interfaces(&handle, &efi_hakios_rpmb_guid, &hakios_rpmb_protocol, NULL);
}
