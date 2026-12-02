# OtpDt
Implementing digital twins using Elixir and the OTP framework

## Installation

If [available in Hex](https://hex.pm/docs/publish), the package can be installed
by adding `otp_dt` to your list of dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:otp_dt, "~> 0.1.0"}
  ]
end
```

Documentation can be generated with [ExDoc](https://github.com/elixir-lang/ex_doc)
and published on [HexDocs](https://hexdocs.pm). Once published, the docs can
be found at <https://hexdocs.pm/otp_dt>.

## Architecture
There are two proposed architectures for the project.
![System architecture](assets/system-arch.png)

![System architecture from statement of work](assets/system-arch-sow.png)
# Operation
> [!WARNING]
> Must have a `.env` file in `elixir/` that
> contains `TRANSLINK_API_KEY=`

For first-time startups, run fetcher and
setup database before running `start.sh`.

```bash
cd elixir
chmod +x start.sh
./start.sh
```

Send a private message to the collaborators for access to Trello.



