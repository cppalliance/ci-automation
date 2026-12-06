#!/bin/bash

# See docs at https://github.com/cppalliance/ci-automation/blob/master/scripts/docs/README.md

set -e

scriptname="lcov-jenkins-gcc-13.sh"
echo "Starting $scriptname"

# READ IN COMMAND-LINE OPTIONS

TEMP=$(getopt -o h:: --long help::,skip-gcovr::,skip-genhtml::,skip-diff-report::,only-gcovr:: -- "$@")
eval set -- "$TEMP"

# extract options and their arguments into variables.
while true ; do
    case "$1" in
        -h|--help)
            helpmessage="""
usage: $scriptname [-h] [--skip-gcovr] [--skip-genhtml] [--skip-diff-report] [--only-gcovr]

Builds library documentation.

optional arguments:
  -h, --help            Show this help message and exit
  --skip-gcovr          Don't run gcovr
  --skip-genhtml        Don't run genhtml
  --skip-diff-report    Don't run the diff-report
  --only-gcovr          Only run the main gcovr report, which is the same as multiple
                        skip options.
                        If the goal is to run gcovr, this is the preferred method
                        since this flag can be modified to skip other steps later.
"""

            echo ""
            echo "$helpmessage" ;
            echo ""
            exit 0
            ;;
        --skip-gcovr)
            skipgcovroption="yes" ; shift 2 ;;
        --skip-genhtml)
            skipgenhtmloption="yes" ; shift 2 ;;
        --skip-diff-report)
            skipdiffreportoption="yes" ; shift 2 ;;
        --only-gcovr)
            skipdiffreportoption="yes" ; skipgenhtmloption="yes" ; shift 2 ;;
        --) shift ; break ;;
        *) echo "Internal error!" ; exit 1 ;;
    esac
done

timestamp=$(date +"%Y-%m-%d-%H-%M-%S")

env

if [ -z "${REPONAME}" ]; then
        echo "Please set the env variable REPONAME"
        exit 1
fi

if [ -z "${ORGANIZATION}" ]; then
        echo "Please set the env variable ORGANIZATION"
        exit 1
fi

if [ "${BOOST_BRANCH_COVERAGE}" = "0" ]; then
    export LCOV_BRANCH_COVERAGE=0
    export GCOVR_BRANCH_COVERAGE=0
elif [ "${BOOST_BRANCH_COVERAGE}" = "1" ]; then
    export LCOV_BRANCH_COVERAGE=1
    export GCOVR_BRANCH_COVERAGE=1
fi

# Default of GCOVR_BRANCH_COVERAGE is 0 -> no branch coverage report
# That may be overwritten by BOOST_BRANCH_COVERAGE, above.
: "${GCOVR_BRANCH_COVERAGE:=0}"

GCOVR_EXTRA_OPTIONS=(--gcov-ignore-parse-errors=suspicious_hits.warn_once_per_file)
if [ "${GCOVR_BRANCH_COVERAGE}" = "0" ]; then
    GCOVR_EXTRA_OPTIONS+=(--exclude-branches-by-pattern='.*')
fi

# export USER=$(whoami)
# echo "USER is ${USER}"

# these packages are already installed on containers.
sudo apt-get update
sudo apt-get install -y python3-pip sudo git curl jq

# codecov.sh installs perl packages also
# sudo apt-get install -y libcapture-tiny-perl libdatetime-perl libdatetime-format-dateparse-perl
sudo apt-get install -y libdatetime-format-dateparse-perl

# expecting a venv to already exist in /opt/venv.
export pythonvirtenvpath=/opt/venv
if [ -f ${pythonvirtenvpath}/bin/activate ]; then
    # shellcheck source=/dev/null
    source ${pythonvirtenvpath}/bin/activate
fi

# pip install --upgrade gcovr==8.6 || true
# pip install --upgrade git+https://github.com/Spacetown/gcovr.git@05cbbc6f769da3671a3f659ad99198bac4d62dee || true
# pip install --upgrade git+https://github.com/gcovr/gcovr.git@8dc1762283bbc30044f12e998b78e7f762e0f849 || true # multiple months. working fine.
# pip install --upgrade git+https://github.com/gcovr/gcovr.git@2c6adcb521e88149c9256002ff95de8853bd6573 || true # right after new templates merge. problem.
# pip install --upgrade git+https://github.com/gcovr/gcovr.git@30a3fa2f36de12dd3694f26adce14c168563693e || true # new template bug fixes. Testing.
# pip install --upgrade git+https://github.com/sdarwin/gcovr.git@c9c6f97d9718dedd115f629e2a3a9449b1b606de || true # Adjust tree data root.
# pip install --upgrade git+https://github.com/gcovr/gcovr.git@4e5cbc28adcfcfd9eb60f5af4ef8730869cf5945 || true # Adjust tree data root.
pip install --upgrade git+https://github.com/gcovr/gcovr.git@main || true # After merge of all fixes. In 'main'.
# pip install --upgrade git+https://github.com/gcovr/gcovr.git@40f128c6e113c4c49b0212bbb099930a49f66fac || true # Test PR excluded metrics

gcovr --version

export B2_TOOLSET="gcc-13"
export LCOV_VERSION="v2.3"
export LCOV_OPTIONS="--ignore-errors mismatch"

export REPO_NAME=${ORGANIZATION}/${REPONAME}
export PATH=~/.local/bin:/usr/local/bin:$PATH
export BOOST_CI_CODECOV_IO_UPLOAD="skip"

# lcov will be present later
export PATH=/tmp/lcov/bin:$PATH
# command -v lcov
# lcov --version

collect_coverage () {

    git clone https://github.com/boostorg/boost-ci.git boost-ci-cloned --depth 1
    cp -prf boost-ci-cloned/ci .
    rm -rf boost-ci-cloned

    SELF=$(basename "$REPO_NAME")
    export SELF
    BOOST_CI_SRC_FOLDER=$(pwd)
    export BOOST_CI_SRC_FOLDER

    echo "In collect_coverage. Running common_install.sh"
    # shellcheck source=/dev/null
    . ./ci/common_install.sh

    # Formatted such as "cppalliance/buffers cppalliance/http-proto"
    for EXTRA_LIB in ${EXTRA_BOOST_LIBRARIES}; do
        EXTRA_LIB_REPO=$(basename "$EXTRA_LIB")
        if [ ! -d "$BOOST_ROOT/libs/${EXTRA_LIB_REPO}" ]; then
            pushd "$BOOST_ROOT/libs"
            git clone "https://github.com/${EXTRA_LIB}" -b "$BOOST_BRANCH" --depth 1
            popd
        fi
    done

    echo "In collect_coverage. Running codecov.sh"
    cd "$BOOST_ROOT/libs/$SELF"
    ci/travis/codecov.sh

    cd "$BOOST_CI_SRC_FOLDER"

    # lcov --ignore-errors unused --remove coverage.info -o coverage_filtered.info '*/test/*' '*/extra/*' '*/example/*'
    lcov --ignore-errors unused --extract coverage.info "*/boost/$SELF/*" "*/$SELF/src/*" -o coverage_filtered.info
    sed "s|${BOOST_ROOT}/boost/$SELF|${BOOST_ROOT}/libs/$SELF/include/boost/$SELF|g" coverage_filtered.info > coverage_remapped.info

}

collect_coverage

# Now the tracefile is coverage_filtered.info
if [ ! "$skipgenhtmloption" = "yes" ]; then
    genhtml --show-navigation -o genhtml coverage_remapped.info
fi

#########################
#
# gcovr
#
#########################

if [ ! "$skipgcovroption" = "yes" ]; then

    GCOVRFILTER1=".*/boost/$SELF/.*"
    GCOVRFILTER2=".*/$SELF/src/.*"
    if [ -d "gcovr" ]; then
        rm -r gcovr
    fi
    mkdir gcovr
    cd ../boost-root
    if [ ! -d ci-automation ]; then
        git clone -b master https://github.com/cppalliance/ci-automation
        cd ci-automation
        git branch -vv || true
        cd .. 
    else
        cd ci-automation
        git pull || true
        git branch -vv || true
        cd ..
    fi

    outputlocation="$BOOST_CI_SRC_FOLDER/gcovr"

    # First pass, output json
    gcovr "${GCOVR_EXTRA_OPTIONS[@]}" --merge-mode-functions separate --sort uncovered-percent --html-title "$REPONAME" --merge-lines --exclude-unreachable-branches --exclude-throw-branches --exclude '.*/test/.*' --exclude '.*/extra/.*' --exclude '.*/example/.*'  --exclude '.*/examples/.*' --filter "$GCOVRFILTER1" --filter "$GCOVRFILTER2" --html --output "${outputlocation}/index.html" --json-summary-pretty --json-summary "${outputlocation}/summary.json" --json "${outputlocation}/coverage-raw.json"

    # Fix paths
    python3 "ci-automation/scripts/fix_paths.py" \
        "$outputlocation/coverage-raw.json" \
        "$outputlocation/coverage-fixed.json" \
        --repo "$REPONAME"

    # Copy source directories so gcovr can find source files at repo-relative paths
    # (symlinks break gcovr >= 8.9 when .resolve() escapes the root directory)
    rm -rf "$(pwd)/include" "$(pwd)/src"
    cp -r "$BOOST_CI_SRC_FOLDER/include" "$(pwd)/include" 2>/dev/null || true
    cp -r "$BOOST_CI_SRC_FOLDER/src" "$(pwd)/src" 2>/dev/null || true

    # Second pass, generate html
    gcovr "${GCOVR_EXTRA_OPTIONS[@]}" -a "$outputlocation/coverage-fixed.json" \
    --merge-mode-functions separate \
    --merge-lines \
    --html-nested \
    --no-html-self-contained \
    --html-title "$REPONAME" \
    --html \
    --output "$outputlocation/index.html" \
    --json-summary-pretty \
    --html-theme=boost.green \
    --json-summary "$outputlocation/summary.json"

    # --html-template-dir=ci-automation/gcovr-templates/html \
    # --html-theme=boost.green \

    # Second pass, generate html
    # Let's remove many options/flags from the second pass. See above.
    # gcovr "${GCOVR_EXTRA_OPTIONS[@]}" -a "$outputlocation/coverage-fixed.json" --merge-mode-functions separate --sort uncovered-percent --html-nested --html-template-dir=ci-automation/gcovr-templates/html --html-title "$REPONAME" --merge-lines --exclude-unreachable-branches --exclude-throw-branches --exclude '.*/test/.*' --exclude '.*/extra/.*' --exclude '.*/example/.*' --exclude '.*/examples/.*' --html --output "${outputlocation}/index.html" --json-summary-pretty --json-summary "$outputlocation/summary.json"

    ls -al "${outputlocation}"

    # Copy font files to output directory
    cp ci-automation/gcovr-templates/html/*.woff2 "$outputlocation/"

    # Generate tree.json for sidebar navigation.
    # As of gcovr commit 2c6adcb52, gcovr natively builds the directory tree
    # (data_model/container.py:collapse_directories_with_single_child) and
    # injects it into the generated index.js as `window.GCOVR_TREE_DATA = ...`.
    # That obsoletes our custom builder, so we leave it commented out here
    # rather than deleting it, in case we need to fall back to the old
    # HTML-scraping path.
    # python3 "ci-automation/scripts/gcovr_build_tree.py" "${outputlocation}"

    # Generate coverage badges
    python3 "ci-automation/scripts/generate_badges.py" "$outputlocation" --json "$outputlocation/summary.json"

fi

#########################################################################
#
# The following section is to generate a diff-report
#
#########################################################################

if [ ! "$skipdiffreportoption" = "yes" ]; then

    #########################
    #
    # Collect coverage again the same way on the target branch, usually develop
    #
    #########################

    # preparation:

    # "$CHANGE_TARGET" is a variable from multibranch-pipeline.
    TARGET_BRANCH="${CHANGE_TARGET:-develop}"

    cd "$BOOST_CI_SRC_FOLDER"
    BOOST_CI_SRC_FOLDER_ORIG=$BOOST_CI_SRC_FOLDER
    rm -rf ../boost-root
    cd ..
    # It was possible to have the new folder be named $SELF.
    # But just to be extra careful, choose another name such as
    ADIRNAME=${SELF}-target-branch-iteration
    if [ -d "$ADIRNAME" ]; then
        mv "$ADIRNAME" "$ADIRNAME.bck.$timestamp"
    fi
    git clone -b "$TARGET_BRANCH" "https://github.com/$ORGANIZATION/$SELF" "$ADIRNAME"
    cd "$ADIRNAME"
    # The "new" BOOST_CI_SRC_FOLDER:
    BOOST_CI_SRC_FOLDER=$(pwd)
    export BOOST_CI_SRC_FOLDER
    BOOST_CI_SRC_FOLDER_TARGET=$(pwd)
    export BOOST_CI_SRC_FOLDER_TARGET

    # done with prep, now everything is the same as before

    collect_coverage

    # diff coverage report generation

    BOOST_CI_SRC_FOLDER=$BOOST_CI_SRC_FOLDER_ORIG
    cd "$BOOST_CI_SRC_FOLDER/.."

    if [ ! -d diff-coverage-report ]; then
        git clone https://github.com/grisumbras/diff-coverage-report
    else
        cd diff-coverage-report
        git pull || true
        cd ..
    fi

    diff -Nru0 --minimal -x '.git' -x '*.info' -x genhtml -x gcovr -x diff-report \
         "$BOOST_CI_SRC_FOLDER_TARGET" "$BOOST_CI_SRC_FOLDER_ORIG" | tee difference

    diff-coverage-report/diff-coverage-report.py -D difference \
        -O "$BOOST_CI_SRC_FOLDER/diff-report" \
        -B "$BOOST_CI_SRC_FOLDER_TARGET/coverage_filtered.info" \
        -T "$BOOST_CI_SRC_FOLDER_ORIG/coverage_filtered.info" \
        -S "$BOOST_CI_SRC_FOLDER_ORIG" \
        -P "$BOOST_CI_SRC_FOLDER_TARGET" "$BOOST_CI_SRC_FOLDER_ORIG" \
           "$BOOST_ROOT/libs/$SELF"      "$BOOST_CI_SRC_FOLDER_ORIG" \
           "$BOOST_ROOT/boost"           "$BOOST_CI_SRC_FOLDER_ORIG/include/boost"

    # In the event that diff-coverage-report.py doesn't run, ensure
    # an empty directory exists anyway to upload to S3.
    mkdir -p "$BOOST_CI_SRC_FOLDER/diff-report"
    touch "$BOOST_CI_SRC_FOLDER/diff-report/test.txt"

    # Done, return everything back.
    cd "$BOOST_CI_SRC_FOLDER"

fi
