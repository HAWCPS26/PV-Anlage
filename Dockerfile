FROM python:3.13-slim

WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY profiles_50hertz.csv profiles.py pv_anlage.py main.py ./

ENV PV_HOST=0.0.0.0 \
    PV_PORT=4843 \
    TICKGEN_URL=opc.tcp://tickgen:4840/AdaptiveEnergySystem/TickGen \
    PV_PROFILE=summer \
    PV_FORECAST_STEPS=4

EXPOSE 4843
CMD ["python", "-u", "main.py"]
