# PrismTUI — system monitor (Elixir / BEAM, actor model). See ../SPEC.md.
# Idiomatic BEAM take on "non-blocking input": a separate reader process does
# the *blocking* stdin read and sends each byte as a message; the main loop
# uses `receive ... after` so the blocking lives in its own process.
defmodule PrismTUI do
  @w 30
  @hist 14
  @bar 10
  @r "\e[0m"
  @cyan "\e[36m"
  @spark [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]

  def read_cpu do
    v =
      File.read!("/proc/stat")
      |> String.split("\n")
      |> hd()
      |> String.split()
      |> tl()
      |> Enum.map(&String.to_integer/1)

    idle = Enum.at(v, 3) + (Enum.at(v, 4) || 0)
    {Enum.sum(v), idle}
  end

  def read_mem do
    m =
      File.read!("/proc/meminfo")
      |> String.split("\n")
      |> Enum.reduce(%{}, fn line, acc ->
        case String.split(line) do
          [k, val | _] -> Map.put(acc, String.trim_trailing(k, ":"), String.to_integer(val))
          _ -> acc
        end
      end)

    total = Map.get(m, "MemTotal", 0)
    avail = Map.get(m, "MemAvailable") || Map.get(m, "MemFree", 0)
    {(total - avail) / 1_048_576, total / 1_048_576}
  end

  def color(p) when p < 50, do: "\e[32m"
  def color(p) when p < 80, do: "\e[33m"
  def color(_), do: "\e[31m"

  def pad(s, cells) when cells < @w, do: s <> String.duplicate(" ", @w - cells)
  def pad(s, _), do: s

  defp ri(x), do: trunc(x + 0.5)
  defp p2(n), do: String.pad_leading(Integer.to_string(n), 2, "0")
  defp f1(x), do: :erlang.float_to_binary(x, decimals: 1)

  def draw(hist, pct, paused) do
    {used, total} = read_mem()
    mempct = if total > 0, do: used / total * 100, else: 0.0

    title = "─ PrismTUI · monitor "
    top = @cyan <> "┌" <> title <> String.duplicate("─", @w - String.length(title)) <> "┐" <> @r
    bottom = @cyan <> "└" <> String.duplicate("─", @w) <> "┘" <> @r

    pct_txt = String.pad_leading(Integer.to_string(ri(pct)), 3) <> "%"

    cpu_c =
      "CPU  " <>
        color(pct) <>
        Enum.map_join(hist, fn v -> Enum.at(@spark, min(8, ri(v / 100 * 8))) end) <>
        @r <> "  " <> color(pct) <> pct_txt <> @r

    fill = ri(mempct / 100 * @bar)
    bar = String.duplicate("█", fill) <> String.duplicate("░", @bar - fill)
    mem_txt = f1(used) <> "/" <> f1(total) <> " GB"
    mem_c = "MEM  " <> color(mempct) <> bar <> @r <> "  " <> mem_txt

    {_, {h, mi, s}} = :calendar.local_time()
    clk = p2(h) <> ":" <> p2(mi) <> ":" <> p2(s)
    t_c = "time " <> clk <> if paused, do: "  \e[33m[PAUSED]" <> @r, else: ""

    rows = [
      box(pad(cpu_c, 5 + @hist + 2 + String.length(pct_txt))),
      box(pad(mem_c, 5 + @bar + 2 + String.length(mem_txt))),
      box(pad(t_c, 5 + 8 + if(paused, do: 10, else: 0))),
      box(pad("[q]uit  [p]ause", 15))
    ]

    w("\e[H" <> Enum.join([top | rows], "\n") <> "\n" <> bottom)
  end

  defp box(content), do: @cyan <> "│" <> @r <> content <> @cyan <> "│" <> @r

  # Write raw bytes straight to fd 1, bypassing Erlang's stdio encoding (OTP 28's
  # tty driver would otherwise re-encode our already-UTF-8 output).
  defp w(data), do: :file.write(Process.get(:out), data)

  defp reader(parent) do
    case IO.binread(:stdio, 1) do
      <<b>> -> send(parent, {:key, b}); reader(parent)
      _ -> :ok
    end
  end

  defp drain(st, old) do
    receive do
      {:key, b} ->
        c = if b >= ?A and b <= ?Z, do: b + 32, else: b

        st =
          cond do
            c == ?q -> cleanup(old); System.halt(0)
            c == ?p -> %{st | paused: not st.paused}
            true -> st
          end

        drain(st, old)
    after
      0 -> st
    end
  end

  defp loop(st, old) do
    st = drain(st, old)
    {_, {_, _, sec}} = :calendar.local_time()

    st =
      if sec != st.last do
        st = %{st | last: sec}

        if st.paused do
          st
        else
          {ct, ci} = read_cpu()
          dt = ct - st.pt
          di = ci - st.pi
          pct = if dt > 0, do: 100.0 * (dt - di) / dt, else: st.pct
          %{st | pct: pct, hist: tl(st.hist) ++ [pct], pt: ct, pi: ci}
        end
      else
        st
      end

    draw(st.hist, st.pct, st.paused)
    Process.sleep(50)
    loop(st, old)
  end

  defp cleanup(old) do
    w("\e[?25h\e[2J\e[H")
    :os.cmd(to_charlist("stty " <> old <> " < /dev/tty"))
  end

  def run do
    old = :os.cmd(~c"stty -g < /dev/tty") |> to_string() |> String.trim()
    :os.cmd(~c"stty -echo -icanon min 1 time 0 < /dev/tty")
    :io.setopts(:standard_io, binary: true)
    {:ok, out} = :file.open(~c"/dev/stdout", [:write, :raw, :binary])
    Process.put(:out, out)
    w("\e[?25l\e[2J")

    parent = self()
    spawn_link(fn -> reader(parent) end)

    {pt, pi} = read_cpu()
    loop(%{paused: false, last: -1, pct: 0.0, hist: List.duplicate(0.0, @hist), pt: pt, pi: pi}, old)
  end
end

PrismTUI.run()
