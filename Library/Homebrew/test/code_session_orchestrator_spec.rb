# frozen_string_literal: true

require "code_session_orchestrator"
require "json"
require "tmpdir"
require "stringio"

RSpec.describe Homebrew::CodeSessionOrchestrator do
  let(:stderr) { StringIO.new }
  let(:base_dir) { Dir.mktmpdir }

  after do
    FileUtils.rm_rf(base_dir)
  end

  describe ".tasks_from_plan" do
    it "parses a valid plan file" do
      plan = {
        "tasks" => [
          { "name" => "task-1", "prompt" => "Do thing 1" },
          { "name" => "task-2", "prompt" => "Do thing 2", "branch" => "custom-branch" },
        ],
        "model"     => "claude-sonnet-4-20250514",
        "max_turns" => 15,
      }
      plan_path = File.join(base_dir, "plan.json")
      File.write(plan_path, JSON.generate(plan))

      tasks = described_class.tasks_from_plan(plan_path)

      expect(tasks.size).to eq(2)
      expect(tasks[0].name).to eq("task-1")
      expect(tasks[0].prompt).to eq("Do thing 1")
      expect(tasks[0].model).to eq("claude-sonnet-4-20250514")
      expect(tasks[0].max_turns).to eq(15)
      expect(tasks[0].branch).to be_nil
      expect(tasks[1].branch).to eq("custom-branch")
    end

    it "allows task-level overrides of plan defaults" do
      plan = {
        "tasks" => [
          { "name" => "t1", "prompt" => "p1", "model" => "opus", "max_turns" => 5 },
        ],
        "model"     => "sonnet",
        "max_turns" => 10,
      }
      plan_path = File.join(base_dir, "plan.json")
      File.write(plan_path, JSON.generate(plan))

      tasks = described_class.tasks_from_plan(plan_path)

      expect(tasks[0].model).to eq("opus")
      expect(tasks[0].max_turns).to eq(5)
    end

    it "parses allowed_tools from plan" do
      plan = {
        "tasks" => [
          { "name" => "t1", "prompt" => "p1", "allowed_tools" => ["Edit", "Read"] },
        ],
      }
      plan_path = File.join(base_dir, "plan.json")
      File.write(plan_path, JSON.generate(plan))

      tasks = described_class.tasks_from_plan(plan_path)

      expect(tasks[0].allowed_tools).to eq(["Edit", "Read"])
    end

    it "raises on missing required fields" do
      plan = { "tasks" => [{ "name" => "t1" }] }
      plan_path = File.join(base_dir, "plan.json")
      File.write(plan_path, JSON.generate(plan))

      expect { described_class.tasks_from_plan(plan_path) }.to raise_error(KeyError)
    end
  end

  describe ".max_concurrent_from_plan" do
    it "reads max_concurrent from plan" do
      plan = { "tasks" => [], "max_concurrent" => 5 }
      plan_path = File.join(base_dir, "plan.json")
      File.write(plan_path, JSON.generate(plan))

      expect(described_class.max_concurrent_from_plan(plan_path)).to eq(5)
    end

    it "returns default when not specified" do
      plan = { "tasks" => [] }
      plan_path = File.join(base_dir, "plan.json")
      File.write(plan_path, JSON.generate(plan))

      expect(described_class.max_concurrent_from_plan(plan_path)).to eq(
        described_class::DEFAULT_MAX_CONCURRENT,
      )
    end
  end

  describe "#build_claude_args" do
    let(:orchestrator) do
      described_class.new(
        tasks:     [],
        model:     "default-model",
        max_turns: 10,
        base_dir:,
        stderr:,
      )
    end

    it "builds basic args with defaults" do
      task = described_class::Task.new(name: "t1", prompt: "Do something")
      args = orchestrator.send(:build_claude_args, task)

      expect(args).to include("-p", "Do something")
      expect(args).to include("--output-format", "text")
      expect(args).to include("--model", "default-model")
      expect(args).to include("--max-turns", "10")
    end

    it "uses task-level model override" do
      task = described_class::Task.new(name: "t1", prompt: "test", model: "task-model")
      args = orchestrator.send(:build_claude_args, task)

      expect(args).to include("--model", "task-model")
      expect(args).not_to include("default-model")
    end

    it "uses task-level max_turns override" do
      task = described_class::Task.new(name: "t1", prompt: "test", max_turns: 20)
      args = orchestrator.send(:build_claude_args, task)

      expect(args).to include("--max-turns", "20")
      expect(args).not_to include("10")
    end

    it "includes allowed tools when specified" do
      task = described_class::Task.new(name: "t1", prompt: "test", allowed_tools: ["Edit", "Read"])
      args = orchestrator.send(:build_claude_args, task)

      expect(args).to include("--allowedTools", "Edit,Read")
    end

    it "omits allowed tools when not specified" do
      task = described_class::Task.new(name: "t1", prompt: "test")
      args = orchestrator.send(:build_claude_args, task)

      expect(args).not_to include("--allowedTools")
    end

    it "omits model when none specified" do
      no_model_orchestrator = described_class.new(
        tasks:     [],
        max_turns: 10,
        base_dir:,
        stderr:,
      )
      task = described_class::Task.new(name: "t1", prompt: "test")
      args = no_model_orchestrator.send(:build_claude_args, task)

      expect(args).not_to include("--model")
    end
  end

  describe "#find_claude_executable" do
    it "raises when claude is not in PATH" do
      orchestrator = described_class.new(
        tasks:    [],
        base_dir:,
        stderr:,
      )

      allow(File).to receive(:executable?).and_return(false)

      expect {
        orchestrator.send(:find_claude_executable)
      }.to raise_error(RuntimeError, /Claude Code CLI/)
    end

    it "finds claude in PATH" do
      claude_dir = File.join(base_dir, "bin")
      FileUtils.mkdir_p(claude_dir)
      claude_path = File.join(claude_dir, "claude")
      FileUtils.touch(claude_path)
      File.chmod(0o755, claude_path)

      orchestrator = described_class.new(
        tasks:    [],
        base_dir:,
        stderr:,
      )

      allow(ENV).to receive(:fetch).with("PATH", "").and_return(claude_dir)

      expect(orchestrator.send(:find_claude_executable)).to eq(claude_path)
    end
  end

  describe "#log" do
    it "writes to stderr with prefix" do
      orchestrator = described_class.new(
        tasks:    [],
        base_dir:,
        stderr:,
      )

      orchestrator.send(:log, "test message")

      expect(stderr.string).to include("==> test message")
    end
  end
end
