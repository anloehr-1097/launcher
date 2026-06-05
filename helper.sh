#!/bin/bash

function log_error_or_info() {
    local msg="$1"
    local type_of_message="$2"
    echo "${type_of_message}: ${msg}" >&2
}
