// SPDX-License-Identifier: BSD-3-Clause

// Copyright 2026 Open Trust Group. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#pragma once

#include <stddef.h>
#include <stdint.h>

// Nebula's license service, which NORA does not have (it is a TEE service).
// The hypervisor's VMM asks it, before it creates a user VM, how many VMs
// the license allows (nbl_act_feature(NMT_ACT_FEAT_MAX_VM) in hee-trusty's
// libnbl_nmt_tee). NORA answers that request with the value of Nebula's
// default rules (nbl_license_srv/default_rules/hyp_license.json,
// "max_vm": 4), and every other request with ERR_NOT_SUPPORTED, in two
// places that share this code: on NORA's own zircon, whose Trusty is a
// stand-in, nora/trusty's libc-trusty serves a connection to the port in
// the caller's process; on a Trusty with IPC, nora_license_srv
// (license_srv.c) registers the port.
//
// The wire format is nbl_fwk's stream (nbl_fwk/src/_stream.h): a 16-byte
// header, then the parameters packed in order, an int as 4 bytes and a
// buffer as its 4-byte size and its bytes. The request is
//   int LICENSE_SEND_NMT_DATA, buffer nmt_cmd_req_t
// and the answer
//   int status, buffer nmt_cmd_rsp_t (its error field carries the value).
#define LICENSE_SEND_NMT_DATA 2                               // command.h
#define NMT_API_VERSION 0x2                                   // _nmt.h
#define NMT_CMD_ACT_FEATURE 11                                // _nmt.h
#define NMT_ACT_FEAT_MAX_VM 2                                 // nmt_tee.h
#define LICENSE_MAX_VM 4                                      // hyp_license.json

#define NBL_STM_HEADER_MAGIC 0x3d61e8e7  // _stream.h
#define NBL_STM_VERSION 1

typedef struct {
    uint32_t magic;
    uint16_t version;
    uint16_t handle_table;
    uint32_t reserves[2];
} stm_header_t;

typedef struct {  // nmt_cmd_req_v2
    uint32_t version;
    uint32_t cmd;
    uint32_t payload_offset;
    uint32_t payload_size;
    uint32_t product;
    uint32_t reserve[2];
} nmt_req_t;

typedef struct {  // nmt_cmd_rsp_v2
    uint32_t version;
    int32_t error;
    uint32_t payload_offset;
    uint32_t payload_size;
    uint32_t reserve[2];
} nmt_rsp_t;

// The answer: header, status, then the response buffer's size and bytes.
typedef struct {
    stm_header_t header;
    int32_t status;
    uint32_t rsp_size;
    nmt_rsp_t rsp;
} __attribute__((packed)) nora_license_answer_t;

#ifdef __cplusplus
extern "C" {
#endif

// The answer to the license request in |buf| (|len| bytes, a whole message).
void nora_license_answer(const uint8_t* buf, size_t len, nora_license_answer_t* answer);

#ifdef __cplusplus
}
#endif
