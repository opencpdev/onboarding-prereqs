# =============================================================================
# variables.tf — root input variables.
# `input_file` is the single knob: everything except the backend (which HCL
# can't read variables into, DL-T1) flows from this file via locals.tf.
# The `validation` block on this variable (file exists/readable, PRD §9) lands
# in Tracker B-08 — kept out of B-01's scope.
# =============================================================================
variable "input_file" {
  description = "Path to the input.yaml config file (single source of truth, PRD §9)."
  type        = string
  default     = "inputs/input.example.yaml"

  validation {
    condition     = fileexists(var.input_file)
    error_message = "var.input_file (\"${var.input_file}\") does not exist or is not readable."
  }
}
