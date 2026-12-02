alias TranslinkDb.Query.{BestRoute, UpcomingRides}

defmodule TranslinkDb.Query.Server do
  use GenServer

  def start_link(_) do
    GenServer.start_link(
      __MODULE__,
      nil,
      name: {:global, __MODULE__}
    )
  end

  @impl GenServer
  def init(_) do
    {:ok, nil}
  end

  @impl GenServer
  def handle_call({:route, src, des}, _from, _state) do
    {:reply, BestRoute.find(src, des), nil}
  end

  @impl GenServer
  def handle_call({:route, src, des, time}, _from, _state) do
    {:reply, BestRoute.find(src, des, time), nil}
  end

  @impl GenServer
  def handle_call({:upcoming_rides, stop, route, time}, _from, _state) do
    {:reply, UpcomingRides.get(stop, route, time), nil}
  end

  @impl GenServer
  def handle_call({:upcoming_rides, stop, route}, _from, _state) do
    {:reply, UpcomingRides.get(stop, route), nil}
  end

  @impl GenServer
  def handle_call({:upcoming_rides, stop}, _from, _state) do
    {:reply, UpcomingRides.get(stop), nil}
  end
end
