# typed: strict
# frozen_string_literal: true

require "json"
require "open3"
require "fileutils"
require "tmpdir"

module Homebrew
  # Orchestrates multiple Claude Code sessions working in parallel.
  # Each session runs in an isolated git worktree with its own branch.
  class CodeSessionOrchestrator
    DEFAULT_MAX_CONCURRENT = T.let(3, Integer)
    DEFAULT_MAX_TURNS = T.let(10, Integer)
    WORKTREE_PREFIX = T.let("brew-code-sessions", String)

    class Task < T::Struct
      const :name, String
      const :prompt, String
      const :branch, T.nilable(String), default: nil
      const :allowed_tools, T.nilable(T::Array[String]), default: nil
      const :model, T.nilable(String), default: nil
      const :max_turns, T.nilable(Integer), default: nil
    end

    class SessionResult < T::Struct
      const :task, Task
      const :output, String
      const :exit_status, Integer
      const :duration, Float
      const :worktree_path, T.nilable(String)
    end

    sig {
      params(
        tasks:          T::Array[Task],
        max_concurrent: Integer,
        model:          T.nilable(String),
        max_turns:      Integer,
        base_dir:       String,
        stderr:         T.any(IO, StringIO),
      ).void
    }
    def initialize(tasks:, max_concurrent: DEFAULT_MAX_CONCURRENT, model: nil,
                   max_turns: DEFAULT_MAX_TURNS, base_dir: Dir.pwd, stderr: $stderr)
      @tasks = T.let(tasks, T::Array[Task])
      @max_concurrent = T.let(max_concurrent, Integer)
      @model = T.let(model, T.nilable(String))
      @max_turns = T.let(max_turns, Integer)
      @base_dir = T.let(base_dir, String)
      @stderr = T.let(stderr, T.any(IO, StringIO))
      @worktrees = T.let([], T::Array[String])
      @worktree_mutex = T.let(Mutex.new, Mutex)
      @claude_executable = T.let(nil, T.nilable(String))
    end

    sig { params(json_path: String).returns(T::Array[Task]) }
    def self.tasks_from_plan(json_path)
      plan = JSON.parse(File.read(json_path))
      tasks_data = plan.fetch("tasks")
      default_model = plan["model"]
      default_max_turns = plan["max_turns"]

      tasks_data.map do |t|
        Task.new(
          name:          t.fetch("name"),
          prompt:        t.fetch("prompt"),
          branch:        t["branch"],
          allowed_tools: t["allowed_tools"],
          model:         t["model"] || default_model,
          max_turns:     t["max_turns"] || default_max_turns,
        )
      end
    end

    sig { params(json_path: String).returns(Integer) }
    def self.max_concurrent_from_plan(json_path)
      plan = JSON.parse(File.read(json_path))
      plan.fetch("max_concurrent", DEFAULT_MAX_CONCURRENT)
    end

    sig { returns(T::Array[SessionResult]) }
    def run
      @claude_executable = find_claude_executable

      prune_worktrees
      log("Starting #{@tasks.size} session(s) (max concurrent: #{@max_concurrent})")

      results = T.let([], T::Array[SessionResult])
      task_queue = @tasks.dup
      active_threads = T.let([], T::Array[Thread])
      results_mutex = Mutex.new

      while task_queue.any? || active_threads.any?
        active_threads.select!(&:alive?)

        while active_threads.size < @max_concurrent && task_queue.any?
          task = task_queue.shift
          next if task.nil?

          thread = Thread.new(task) do |t|
            result = run_session(t)
            results_mutex.synchronize { results << result }
          end
          active_threads << thread
        end

        sleep 0.5 if active_threads.any?
      end

      results
    ensure
      cleanup_worktrees
    end

    private

    sig { returns(String) }
    def find_claude_executable
      ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).each do |dir|
        path = File.join(dir, "claude")
        return path if File.executable?(path) && !File.directory?(path)
      end

      raise "Claude Code CLI (`claude`) not found in PATH. " \
            "Install it with: npm install -g @anthropic-ai/claude-code"
    end

    sig { params(task: Task).returns(SessionResult) }
    def run_session(task)
      start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      worktree_path = setup_worktree(task)

      log("Starting task: #{task.name}")

      claude_args = build_claude_args(task)
      output, exit_status = run_claude(claude_args, worktree_path)

      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time
      log("Completed task: #{task.name} (exit: #{exit_status}, #{duration.round(1)}s)")

      SessionResult.new(
        task:,
        output:,
        exit_status:,
        duration:,
        worktree_path:,
      )
    rescue => e
      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - (start_time || 0.0)

      log("Failed task: #{task.name} - #{e.message}")

      SessionResult.new(
        task:,
        output:        "Error: #{e.message}",
        exit_status:   1,
        duration:,
        worktree_path: nil,
      )
    end

    sig { params(task: Task).returns(String) }
    def setup_worktree(task)
      branch = task.branch || "code-sessions/#{task.name}"
      worktree_dir = File.join(Dir.tmpdir, WORKTREE_PREFIX, task.name)

      # Clean up stale worktree if it exists
      if Dir.exist?(worktree_dir)
        begin
          git(["worktree", "remove", "--force", worktree_dir])
        rescue RuntimeError
          FileUtils.rm_rf(worktree_dir)
        end
      end

      # Create worktree with branch (force-reset branch if it already exists)
      git(["worktree", "add", "-B", branch, worktree_dir, "HEAD"])

      @worktree_mutex.synchronize { @worktrees << worktree_dir }
      worktree_dir
    end

    sig { void }
    def prune_worktrees
      git(["worktree", "prune"])
    rescue RuntimeError
      # Ignore prune errors
    end

    sig { void }
    def cleanup_worktrees
      worktrees = @worktree_mutex.synchronize { @worktrees.dup }
      worktrees.each do |worktree|
        git(["worktree", "remove", "--force", worktree])
      rescue RuntimeError => e
        log("Warning: Failed to clean up worktree #{worktree}: #{e.message}")
      end

      prune_worktrees
    end

    sig { params(args: T::Array[String]).returns(String) }
    def git(args)
      output, status = Open3.capture2e("git", *args, chdir: @base_dir)
      raise "git #{args.first} failed: #{output.strip}" unless status.success?

      output
    end

    sig { params(task: Task).returns(T::Array[String]) }
    def build_claude_args(task)
      args = T.let(["-p", task.prompt, "--output-format", "text"], T::Array[String])

      model = task.model || @model
      args.push("--model", model) if model

      max_turns = task.max_turns || @max_turns
      args.push("--max-turns", max_turns.to_s)

      if (tools = task.allowed_tools) && tools.any?
        args.push("--allowedTools", tools.join(","))
      end

      args
    end

    sig { params(claude_args: T::Array[String], worktree_path: String).returns([String, Integer]) }
    def run_claude(claude_args, worktree_path)
      output, status = Open3.capture2e(
        T.must(@claude_executable), *claude_args,
        chdir: worktree_path,
      )

      [output, status.exitstatus || 1]
    end

    sig { params(message: String).void }
    def log(message)
      @stderr.puts("==> #{message}")
      @stderr.flush
    end
  end
end
