# Makefile for kube-ipfs-image-distributor
# ----------------------------------------

PLUGIN_NAME = ipfs-snapshotter
PLUGIN_DIR  = src/go-plugins
PLUGIN_SRC  = $(PLUGIN_DIR)/snapshotter.go
PLUGIN_BIN  = $(PLUGIN_DIR)/$(PLUGIN_NAME)

# Go build flags
GO_FLAGS = -v

.PHONY: all build-plugin clean run-plugin

# 預設目標：編譯 plugin
all: build-plugin

# 測試用 CLI 版本
build-plugin:
	@echo "🔨 Building IPFS snapshotter plugin..."
	@cd $(PLUGIN_DIR) && go build $(GO_FLAGS) -o $(PLUGIN_NAME)
	@echo "✅ Build done: $(PLUGIN_BIN)"

# 🧹 清除舊的編譯結果
clean:
	@echo "🧹 Cleaning build artifacts..."
	@rm -f $(PLUGIN_BIN)
	@echo "✅ Clean done."

# 🚀 測試執行 plugin
# 用法：make run-plugin KEY=my-snapshot CID=Qm123abc
run-plugin:
	@echo "🚀 Running snapshotter test..."
	@if [ -z "$(KEY)" ] || [ -z "$(CID)" ]; then \
		echo "❌ Usage: make run-plugin KEY=<snapshot-key> CID=<ipfs-cid>"; exit 1; \
	fi
	@SNAPSHOTTER_ROOT=/tmp/snapshots IPFS_API=http://localhost:5001 \
		$(PLUGIN_BIN) $(KEY) $(CID)

# 給 containerd 用的正式 plugin
build-containerd:
	@echo "🧩 Building containerd-compatible snapshotter plugin..."
	@cd $(PLUGIN_DIR) && go build $(GO_FLAGS) -o ipfs-snapshotter snapshotter.go
	@echo "✅ Output: $(PLUGIN_DIR)/ipfs-snapshotter"
