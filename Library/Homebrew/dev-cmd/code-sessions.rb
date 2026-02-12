# typed: strict
# frozen_string_literal: true

require "abstract_command"

module Homebrew
  module DevCmd
    class CodeSessions < AbstractCommand
      cmd_args do
        description <<~EOS
          Orchestrate teams of Claude Code sessions to work on tasks in parallel.

          Each session runs in an isolated git worktree with its own branch,
          allowing multiple Claude Code instances to work simultaneously without conflicts.

          Use `--plan` to provide a JSON plan file with task definitions, or `--prompt`
          for a quick single-session run. Branches are preserved after sessions complete
          so results can be inspected and merged.

          Plan file format:
            {
              "tasks": [
                {
                  "name": "task-name",
                  "prompt": "What Claude should do",
                  "branch": "optional-branch-name",
                  "allowed_tools": ["Edit", "Read", "Bash"],
                  "model": "claude-sonnet-4-20250514",
                  "max_turns": 15
                }
              ],
              "max_concurrent": 3,
              "model": "claude-sonnet-4-20250514",
              "max_turns": 10
            }
        EOS
        flag "--plan=",
             description: "Path to a JSON plan file defining tasks to orchestrate."
        flag "--prompt=",
             description: "Prompt for a single Claude Code session."
        flag "--max-sessions=",
             description: "Maximum number of concurrent sessions. Default: 3."
        flag "--model=",
             description: "Claude model to use for all sessions."
        flag "--max-turns=",
             description: "Maximum number of agentic turns per session. Default: 10."
        switch "--sequential",
               description: "Run sessions one at a time instead of in parallel."
        named_args :none
      end

      sig { override.void }
      def run
        require "code_session_orchestrator"

        plan_path = args.plan
        prompt = args.prompt

        odie "Provide either --plan or --prompt." if plan_path.nil? && prompt.nil?
        odie "Provide either --plan or --prompt, not both." if plan_path && prompt

        tasks = if plan_path
          CodeSessionOrchestrator.tasks_from_plan(T.must(plan_path))
        else
          [CodeSessionOrchestrator::Task.new(
            name:   "session-1",
            prompt: T.must(prompt),
          )]
        end

        max_concurrent = if args.sequential?
          1
        elsif args.max_sessions
          T.must(args.max_sessions).to_i
        elsif plan_path
          CodeSessionOrchestrator.max_concurrent_from_plan(T.must(plan_path))
        else
          CodeSessionOrchestrator::DEFAULT_MAX_CONCURRENT
        end

        max_turns = if args.max_turns
          T.must(args.max_turns).to_i
        else
          CodeSessionOrchestrator::DEFAULT_MAX_TURNS
        end

        orchestrator = CodeSessionOrchestrator.new(
          tasks:,
          max_concurrent:,
          model:     args.model,
          max_turns:,
        )

        results = orchestrator.run

        ohai "Session Results"
        results.each do |result|
          status_marker = result.exit_status.zero? ? "PASS" : "FAIL"
          puts "  [#{status_marker}] #{result.task.name} (#{result.duration.round(1)}s)"
        end

        results.each do |result|
          puts
          ohai "Output: #{result.task.name}"
          puts result.output
        end

        failed = results.count { |r| !r.exit_status.zero? }
        odie "#{failed} session(s) failed" if failed.positive?
      end
    end
  end
end
