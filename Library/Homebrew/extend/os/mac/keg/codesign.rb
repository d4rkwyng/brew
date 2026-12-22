# typed: strict
# frozen_string_literal: true

module OS
  module Mac
    module Keg
      sig { params(file: String).void }
      def codesign_patched_binary(file)
        unless ::Hardware::CPU.arm?
          # Intel macOS rejects ruby-macho's ad-hoc signatures on larger
          # binaries and does not require unsigned binaries to be signed,
          # so use `codesign` to re-sign only the binaries whose existing
          # signature our modifications have just broken:
          # https://github.com/Homebrew/brew/issues/23418
          result = system_command("codesign", args: ["--verify", file], print_stderr: false)
          return unless result.stderr.match?(/invalid signature/i)

          odebug "Codesigning #{file}"
          return if SystemCommand.quiet_system("codesign", "--sign", "-", "--force",
                                               "--preserve-metadata=entitlements,requirements,flags,runtime",
                                               file)

          # If codesigning fails, retry on a new inode at a different path.
          # Sign before moving it back, as macOS may restore com.apple.provenance
          # at the original path.
          Dir::Tmpname.create("workaround") do |tmppath|
            FileUtils.cp file, tmppath

            odebug "Codesigning (2nd try) #{file}"
            result = system_command("codesign", args: [
              "--sign", "-", "--force",
              "--preserve-metadata=entitlements,requirements,flags,runtime",
              tmppath
            ], print_stderr: false)
            FileUtils.mv tmppath, file if result.success?
          ensure
            FileUtils.rm_f tmppath
          end
          return if result.success?

          onoe <<~EOS
            Failed applying an ad-hoc signature to #{file}:
            #{result.stderr}
          EOS
          return
        end

        require "macho"

        odebug "Codesigning #{file}"
        MachO.codesign! file
      rescue MachO::CodeSigningError => e
        onoe <<~EOS
          Failed applying an ad-hoc signature to #{file}:
          #{e.message}
        EOS
      end

      # Each `codesign` shell-out briefly holds three pipes (six descriptors),
      # `Process.spawn`'s two-descriptor status pipe and possibly `Tty.width`'s
      # `tput` pipe, so budget this many descriptors per signing thread.
      CODESIGN_DESCRIPTORS_PER_THREAD = 10
      # Leave descriptors free for the main thread and whatever else is running.
      CODESIGN_DESCRIPTOR_RESERVE = 16
      private_constant :CODESIGN_DESCRIPTORS_PER_THREAD, :CODESIGN_DESCRIPTOR_RESERVE

      # macOS defaults to a soft limit of 256 descriptors, and a parent
      # process may already have passed many of them down to us, so size the
      # signing pool by the descriptors actually free rather than by CPU count.
      sig { params(files: T::Array[::Pathname]).returns(Integer) }
      def codesign_thread_count(files)
        threads = [files.length, ::Hardware::CPU.cores].min
        soft_limit = Process.getrlimit(:NOFILE).first
        # `/dev/fd` lists this process's open descriptors (plus the one used to read it).
        free = soft_limit - Dir.children("/dev/fd").length - CODESIGN_DESCRIPTOR_RESERVE
        (free / CODESIGN_DESCRIPTORS_PER_THREAD).clamp(1, threads)
      rescue SystemCallError
        1
      end

      sig { params(files: T::Array[::Pathname]).void }
      def codesign_patched_binaries(files)
        return if files.empty?

        # Codesigning shells out on Intel and hashes every page of the file on
        # Apple Silicon, so parallelise it across files.
        queue = Queue.new
        files.each { queue << it }
        queue.close
        Array.new(codesign_thread_count(files)) do
          Thread.new do
            while (file = queue.pop)
              # Signing rewrites the file, which may not be user-writable.
              Utils::Path.ensure_writable(file) { codesign_patched_binary(file.to_s) }
            end
          end
        end.each(&:join)
      end
    end
  end
end
