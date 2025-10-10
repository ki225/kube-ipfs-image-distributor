#!/bin/bash
# Comprehensive Test Suite for IPFS Image Upload/Download
# 完整的 IPFS 映像上傳/下載測試套件

set -e

# 顏色定義
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 函數定義
print_header() {
    echo ""
    echo "======================================"
    echo ">>> $1"
    echo "======================================"
}

print_test() {
    echo ""
    echo -e "${BLUE}[TEST $1/$2]${NC} $3"
}

print_success() {
    echo -e "${GREEN}[OK]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_info() {
    echo -e "${YELLOW}[INFO]${NC} $1"
}

# 檢查先決條件
check_prerequisites() {
    print_header "Checking Prerequisites"
    
    if ! curl -s http://localhost:5001/api/v0/version > /dev/null 2>&1; then
        print_error "IPFS daemon is not running on localhost:5001"
        exit 1
    fi
    print_success "IPFS daemon is running"
    
    if ! docker info > /dev/null 2>&1; then
        print_error "Docker is not running"
        exit 1
    fi
    print_success "Docker is running"
    
    if ! kubectl cluster-info > /dev/null 2>&1; then
        print_error "Kubernetes cluster is not accessible"
        exit 1
    fi
    print_success "Kubernetes cluster is accessible"
}

# 測試計數器
TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0

# 測試函數
run_test() {
    local test_name=$1
    local image_name=$2
    local dockerfile=$3
    local test_type=$4
    
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    print_test $TOTAL_TESTS "10" "$test_name"
    
    # 1. 構建並上傳
    print_info "Building and uploading to IPFS..."
    if ! ./src/builder.sh "$image_name" "$dockerfile" > /tmp/test-build.log 2>&1; then
        print_error "Build failed"
        cat /tmp/test-build.log
        FAILED_TESTS=$((FAILED_TESTS + 1))
        return 1
    fi
    print_success "Built and uploaded to IPFS"
    
    # 2. 驗證 registry
    print_info "Verifying registry entry..."
    if ! cat ./configs/registry.json | jq -e ".images[\"$image_name\"]" > /dev/null; then
        print_error "Image not found in registry"
        FAILED_TESTS=$((FAILED_TESTS + 1))
        return 1
    fi
    print_success "Registry entry verified"
    
    # 3. 拉取映像
    print_info "Pulling from IPFS..."
    if ! ./src/puller.sh "$image_name" > /tmp/test-pull.log 2>&1; then
        print_error "Pull failed"
        cat /tmp/test-pull.log
        FAILED_TESTS=$((FAILED_TESTS + 1))
        return 1
    fi
    print_success "Pulled from IPFS"
    
    # 4. 驗證本地 Docker 映像
    print_info "Verifying Docker image..."
    if ! docker images | grep -q "$(echo $image_name | cut -d: -f1)"; then
        print_error "Image not found in local Docker"
        FAILED_TESTS=$((FAILED_TESTS + 1))
        return 1
    fi
    print_success "Docker image verified"
    
    # 5. 載入到 Kubernetes（如果是 kind）
    if kubectl config current-context | grep -q "kind"; then
        print_info "Loading to kind cluster..."
        if ! kind load docker-image "$image_name" --name ipfs-cluster 2>/dev/null; then
            print_error "Failed to load to kind cluster"
            FAILED_TESTS=$((FAILED_TESTS + 1))
            return 1
        fi
        print_success "Loaded to kind cluster"
    fi
    
    # 6. 特定測試類型的驗證
    case $test_type in
        "size")
            print_info "Checking image size..."
            SIZE=$(docker images --format "{{.Size}}" "$image_name")
            print_info "Image size: $SIZE"
            ;;
        "layers")
            print_info "Checking layer count..."
            LAYERS=$(docker history "$image_name" --format "{{.ID}}" | wc -l)
            print_info "Layer count: $LAYERS"
            ;;
        "dedup")
            print_info "Checking deduplication..."
            UNIQUE_LAYERS=$(cat ./configs/registry.json | jq '.layers | length')
            print_info "Unique layers in registry: $UNIQUE_LAYERS"
            ;;
    esac
    
    PASSED_TESTS=$((PASSED_TESTS + 1))
    print_success "Test passed: $test_name"
    return 0
}

# 主測試流程
main() {
    print_header "IPFS Image Distribution Test Suite"
    echo "Start time: $(date)"
    
    check_prerequisites
    
    # 測試 1: 最小映像測試
    run_test "Minimal Image (Alpine)" \
             "test-alpine:v1.0" \
             "./test-dockerfiles/Dockerfile.alpine-base" \
             "size"
    
    # 測試 2: 多層映像測試
    run_test "Multi-Layer Image" \
             "test-multilayer:v1.0" \
             "./test-dockerfiles/Dockerfile.multi-layer" \
             "layers"
    
    # 測試 3: 共享基礎層測試
    run_test "Shared Base Layer" \
             "test-shared:v1.0" \
             "./test-dockerfiles/Dockerfile.shared-base" \
             "dedup"
    
    # 測試 4: 中型映像測試
    run_test "Medium Size Image (Ubuntu)" \
             "test-ubuntu:v1.0" \
             "./test-dockerfiles/Dockerfile.ubuntu-tools" \
             "size"
    
    # 測試 5: 大文件測試
    run_test "Large File Test" \
             "test-large:v1.0" \
             "./test-dockerfiles/Dockerfile.large-file" \
             "size"
    
    # 測試 6: 版本測試 v1
    run_test "Version Test v1" \
             "test-app:v1.0" \
             "./test-dockerfiles/Dockerfile.version-test-v1" \
             "dedup"
    
    # 測試 7: 版本測試 v2（測試層共享）
    run_test "Version Test v2 (Layer Sharing)" \
             "test-app:v2.0" \
             "./test-dockerfiles/Dockerfile.version-test-v2" \
             "dedup"
    
    # 測試 8: 壓縮測試
    run_test "Compression Test" \
             "test-compression:v1.0" \
             "./test-dockerfiles/Dockerfile.compression-test" \
             "size"
    
    # 統計報告
    print_header "Test Results Summary"
    echo "Total tests:   $TOTAL_TESTS"
    echo -e "${GREEN}Passed:        $PASSED_TESTS${NC}"
    if [ $FAILED_TESTS -gt 0 ]; then
        echo -e "${RED}Failed:        $FAILED_TESTS${NC}"
    else
        echo "Failed:        0"
    fi
    
    # Registry 統計
    print_header "Registry Statistics"
    TOTAL_IMAGES=$(cat ./configs/registry.json | jq '.images | length')
    TOTAL_LAYERS=$(cat ./configs/registry.json | jq '.layers | length')
    echo "Total images:  $TOTAL_IMAGES"
    echo "Unique layers: $TOTAL_LAYERS"
    if [ $TOTAL_IMAGES -gt 0 ]; then
        AVG_LAYERS=$((TOTAL_LAYERS * 100 / TOTAL_IMAGES))
        echo "Avg layers per image: ${AVG_LAYERS}%"
        DEDUP_SAVING=$((100 - AVG_LAYERS))
        if [ $DEDUP_SAVING -gt 0 ]; then
            echo -e "${GREEN}Deduplication saving: ${DEDUP_SAVING}%${NC}"
        fi
    fi
    
    # 結束時間
    print_header "Test Complete"
    echo "End time: $(date)"
    
    if [ $FAILED_TESTS -eq 0 ]; then
        print_success "All tests passed!"
        exit 0
    else
        print_error "Some tests failed. Check logs above."
        exit 1
    fi
}

# 執行主程序
main
