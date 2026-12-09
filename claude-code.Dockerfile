# syntax=docker/dockerfile:1

ARG PYTHON_IMAGE_TAG=3.8.19-alpine
ARG NGROK_IMAGE_TAG=alpine

FROM ngrok/ngrok:${NGROK_IMAGE_TAG} AS ngrok

FROM python:${PYTHON_IMAGE_TAG} AS python

ARG USER_NAME="claude"
ARG CLAUDE_DOWNLOADS_URL=https://downloads.claude.ai
ARG UV_INSTALL_URL=https://astral.sh/uv/install.sh

ENV LANG=C.UTF-8 \
    PYTHONUNBUFFERED=1 \
    SHELL=/bin/bash

SHELL ["/bin/ash", "-eo", "pipefail", "-c"]

# ngrok is a static binary: no runtime dependencies
COPY --from=ngrok /bin/ngrok /usr/local/bin/ngrok

COPY ./entrypoint.sh /

RUN --mount=type=cache,target=/var/cache/apk,sharing=locked \
    wget -qO /etc/apk/keys/claude-code.rsa.pub "${CLAUDE_DOWNLOADS_URL}/keys/claude-code.rsa.pub" \
    && echo "${CLAUDE_DOWNLOADS_URL}/claude-code/apk/stable" >> /etc/apk/repositories \
    && apk add --upgrade --virtual .scan-deps pax-utils \
    # Find shared libs needed by /usr/local binaries but not shipped there.
    # They are resolved against this Alpine's repositories.
    # libpython is skipped: PL/Python links to Alpine's Python, which we don't use.
    && runtime_deps="$(scanelf --needed --nobanner --format '%n#p' --recursive /usr/local \
        | tr ',' '\n' \
        | sort -u \
        | awk '/^libpython/ { next } system("[ -e /usr/local/lib/" $1 " ]") == 0 { next } { print "so:" $1 }')" \
    && apk add --upgrade \
        bash \
        ca-certificates \
        claude-code \
        doas \
        git \
        nodejs \
        npm \
        gcc \
        g++ \
        tzdata \
        ${runtime_deps} \
    && apk del .scan-deps \
    && adduser -D -s /bin/bash "${USER_NAME}" \
    && adduser "${USER_NAME}" wheel \
    && echo 'permit nopass :wheel' > /etc/doas.d/doas.conf \
    && install -d -o "${USER_NAME}" -g "${USER_NAME}" "/home/${USER_NAME}/.claude"
    
USER ${USER_NAME}
WORKDIR /home/${USER_NAME}
ENV PATH="/home/${USER_NAME}/.local/bin:${PATH}"

RUN wget -qO- "${UV_INSTALL_URL}" | sh \
    && uv tool install graphifyy

VOLUME ["/home/${USER_NAME}/.claude"]

ENTRYPOINT [ "/entrypoint.sh" ]