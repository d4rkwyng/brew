# typed: true
# frozen_string_literal: true

require "intelbrew"

RSpec.describe Intelbrew do
  describe ".active?" do
    before do
      allow(Hardware::CPU).to receive(:intel?).and_return(true)
      allow(Homebrew::EnvConfig).to receive(:core_git_remote)
        .and_return("https://github.com/D4RKWYNG/Intelbrew-Core.git")
    end

    it "is true on Intel with Intelbrew's core remote in any case" do
      expect(described_class).to be_active
    end

    it "is false off Intel" do
      allow(Hardware::CPU).to receive(:intel?).and_return(false)
      expect(described_class).not_to be_active
    end

    it "is false with upstream's core remote" do
      allow(Homebrew::EnvConfig).to receive(:core_git_remote).and_return("https://github.com/Homebrew/homebrew-core")
      expect(described_class).not_to be_active
    end
  end
end
