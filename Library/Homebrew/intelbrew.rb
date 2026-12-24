# typed: strict
# frozen_string_literal: true

require "env_config"
require "hardware"

# Intelbrew: a Homebrew fork for Intel Macs whose bottles come from d4rkwyng/intelbrew-core.
module Intelbrew
  CORE_REMOTE = "d4rkwyng/intelbrew-core"

  # Whether this is an Intel machine using Intelbrew's core tap. Every Intelbrew
  # behaviour (issue reporting, the `since:` cap, the notice) keys off this one test.
  sig { returns(T::Boolean) }
  def self.active?
    return false unless ::Hardware::CPU.intel?

    Homebrew::EnvConfig.core_git_remote.downcase.include?(CORE_REMOTE)
  end
end
