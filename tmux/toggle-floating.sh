#!/bin/bash
set -eu

sock=${1:?}
window=${2:?}
action=${3:-toggle}
[[ -S $sock && $window =~ ^@[0-9]+$ ]] || exit 1

# 按最近使用顺序查找收起浮窗后应聚焦的平铺窗格
fmt='#{pane_id} #{pane_floating_flag} #{pane_active} #{pane_x} #{pane_width} #{window_width} #{!=:#{pane-border-lines},none} #{pane_modal_flag} #{@float_restore}'
panes=$(tmux -S "$sock" list-panes -t "$window" -r -O activity -F "$fmt")
tile='' restore_focus='' active_float=0
hide=() show=()
while read -r id floating active x width cols border modal saved; do
  ((modal)) && exit 0
  # swap-pane 交换布局位置，标记却跟着窗格走。只修正错位的两端
  if [[ $action == repair ]]; then
    if [[ -n $saved && $x -lt $cols ]]; then
      show+=(set-option -pu -t "$id" @float_restore \;)
    elif [[ -z $saved && $x -ge $cols ]]; then
      show+=(move-pane -t "$id" "-L$cols" \;)
    fi
    continue
  fi
  if ((!floating)); then
    tile=${tile:-$id}
    continue
  fi

  ((active)) && active_float=1
  if [[ $saved =~ ^(-?[0-9]+):([01])$ ]]; then
    left=${BASH_REMATCH[1]}
    [[ ${BASH_REMATCH[2]} == 1 ]] && restore_focus=$id
    rightmost=$((cols - width - border))
    ((left > rightmost)) && left=$rightmost
    if [[ $action == sync && $active == 0 ]]; then
      left=$((cols + (left < border ? border : left)))
    else
      show+=(set-option -pu -t "$id" @float_restore \;)
    fi
    ((left == x)) || show+=(move-pane -t "$id" "-R$((left - x))" \;)
  elif [[ $action == toggle ]]; then
    # 右移一个窗口宽度，保留原列并避免负坐标拦截滚轮
    offset=$((cols + (x < border ? border - x : 0)))
    hide+=(set-option -p -t "$id" @float_restore "$x:$active" \; move-pane -t "$id" "-R$offset" \;)
  fi
done <<<"$panes"

if ((${#show[@]})); then
  if [[ $action == toggle && $active_float == 0 && -n $restore_focus ]]; then
    show+=(select-pane -t "$restore_focus" \;)
  fi
  tmux -S "$sock" "${show[@]}"
elif [[ $action == toggle && -n $tile && ${#hide[@]} -gt 0 ]]; then
  ((active_float)) && hide=(select-pane -t "$tile" \; "${hide[@]}")
  tmux -S "$sock" "${hide[@]}"
fi
