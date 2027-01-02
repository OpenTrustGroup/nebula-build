// SPDX-License-Identifier: BSD-3-Clause

// Copyright 2026 Open Trust Group. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#include "license_answer.h"

#include <string.h>
#include <uapi/err.h>

void nora_license_answer(const uint8_t* buf, size_t len, nora_license_answer_t* answer) {
    int32_t status = ERR_NOT_SUPPORTED;
    int32_t value = ERR_NOT_SUPPORTED;
    const size_t req_at = sizeof(stm_header_t) + 2 * sizeof(uint32_t);
    if (len >= req_at + sizeof(nmt_req_t)) {
        stm_header_t header;
        int32_t cmd;
        uint32_t req_size;
        nmt_req_t req;
        memcpy(&header, buf, sizeof(header));
        memcpy(&cmd, buf + sizeof(header), sizeof(cmd));
        memcpy(&req_size, buf + sizeof(header) + sizeof(cmd), sizeof(req_size));
        memcpy(&req, buf + req_at, sizeof(req));
        // Only an NMT request is handled at all; of those, only max_vm is
        // answered with a value.
        if (header.magic == NBL_STM_HEADER_MAGIC && cmd == LICENSE_SEND_NMT_DATA &&
            req_size >= sizeof(nmt_req_t)) {
            status = NO_ERROR;
            if (req.cmd == NMT_CMD_ACT_FEATURE && req.product == NMT_ACT_FEAT_MAX_VM) {
                value = LICENSE_MAX_VM;
            }
        }
    }
    memset(answer, 0, sizeof(*answer));
    answer->header.magic = NBL_STM_HEADER_MAGIC;
    answer->header.version = NBL_STM_VERSION;
    answer->status = status;
    answer->rsp_size = sizeof(nmt_rsp_t);
    answer->rsp.version = NMT_API_VERSION;
    answer->rsp.error = value;
    answer->rsp.payload_offset = sizeof(nmt_rsp_t);
}
